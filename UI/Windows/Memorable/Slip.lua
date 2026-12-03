-- Fresh Ink's floating paper and its quiet link inside an open journal.
local _, ns = ...

local UI, Style, L = ns.UI, ns.Style, ns.L
local FONT, Audio = Style.FONT, UI.MemorableAudio
local Slip = {}
UI.MemorableSlip = Slip

local WIDTH, MARGIN, RUBRIC_TOP = 336, 22, 15
local SETTLE, INK_START, INK_END, FINISH = 0.22, 0.12, 0.82, 0.95
local FADE, LINGER, MAX_DWELL = 0.18, 1.5, 20

local paper, inline

local function Clear(frame)
    if not frame then return end
    frame.presentation = nil
    frame:SetScript("OnUpdate", nil)
    frame:SetAlpha(1)
    frame:Hide()
end

function Slip.Hide()
    local preview = paper and paper.presentation and paper.presentation.notice.preview
    Audio.Cancel()
    Clear(paper)
    if not paper then return end
    paper.title:SetText("")
    paper.context:SetText("")
    if preview then UI.Pad.Refresh() end
end

function Slip.HideInline()
    local shown = inline and inline.presentation ~= nil
    Clear(inline)
    if shown then UI.Pad.Refresh() end
end

function Slip.CancelAudio() Audio.Cancel() end

local function Exit(frame)
    local current = frame.presentation
    if current then current.onDone() end
end

local function Open(frame)
    local current = frame.presentation
    if not current or current.notice.preview then return end
    Exit(frame)
    UI.EntryLink.Open(current.notice)
end

local function Fade(frame, current)
    if current.flat then Exit(frame); return end
    local started = GetTime()
    current.fading = true
    frame:SetScript("OnUpdate", function(self)
        if self.presentation ~= current or not current.fading then return end
        local t = (GetTime() - started) / FADE
        if t >= 1 then Exit(self) else self:SetAlpha(1 - math.max(t, 0)) end
    end)
end

local function Schedule(frame, current, delay)
    current.timer = (current.timer or 0) + 1
    local timer = current.timer
    C_Timer.After(math.max(0, delay), function()
        if frame.presentation ~= current or current.timer ~= timer then return end
        local now = GetTime()
        if current.hovered and now < current.limit then
            Schedule(frame, current, current.limit - now)
        else
            Fade(frame, current)
        end
    end)
end

local function Hold(frame, over)
    local current = frame.presentation
    if not current or GetTime() >= current.limit then return end
    if current.hovered == over then return end
    current.hovered = over
    if over then
        if current.fading then
            frame:SetScript("OnUpdate", nil)
            frame:SetAlpha(1)
            current.fading = nil
            Schedule(frame, current, current.limit - GetTime())
        end
    else
        local untilTime = math.min(current.limit, math.max(current.due, GetTime() + LINGER))
        Schedule(frame, current, untilTime - GetTime())
    end
end

local function HoldWith(frame, widget)
    widget:HookScript("OnEnter", function() Hold(frame, true) end)
    widget:HookScript("OnLeave", function()
        local current = frame.presentation
        C_Timer.After(0, function()
            if frame.presentation == current and not frame:IsMouseOver() then Hold(frame, false) end
        end)
    end)
end

local function Present(frame, notice, duration, flat, onDone)
    local now = GetTime()
    local current = { notice = notice, onDone = onDone, flat = flat, started = now,
        due = now + duration, limit = now + duration + MAX_DWELL }
    frame.presentation = current
    frame:Show()
    Hold(frame, frame:IsMouseOver())
    Schedule(frame, current, duration)
    return current
end

local function Ink(frame, reveal)
    local count = math.floor((#frame.ink - 1) * reveal + 0.001)
    for i, piece in ipairs(frame.ink) do
        piece:SetShown(i <= count or (reveal == 1 and i == #frame.ink))
    end
end

local function DrawFlourish(frame)
    local Pen = UI.Pen
    local p = Pen.Resample({ 0, 1.9, 13, 0.4, 28, 0, 39, 0.8, 54, 0.4, 66, -1.9 }, 2.8)
    local quads = {}
    Pen.Stroke(quads, "ARTWORK", p, Pen.Mitres(p), function(i) return 0.55 + 0.25 * math.sin(i / 4) end,
        function() return 0 end, function(i) return 0.55 - 0.24 * i / #p end, Style.RUBRIC)
    for i, quad in ipairs(quads) do
        local texture = frame:CreateTexture(nil, "ARTWORK", nil, 2)
        texture:SetColorTexture(quad.r, quad.g, quad.b, quad.a)
        frame.ink[i] = texture
    end
    local tail = frame:CreateTexture(nil, "ARTWORK", nil, 2)
    tail:SetColorTexture(Style.RUBRIC[1], Style.RUBRIC[2], Style.RUBRIC[3], 0.46)
    tail:SetSize(3.5, 1)
    if tail.SetRotation then tail:SetRotation(-0.32) end
    frame.ink[#quads + 1] = tail
    local function Place(x, y)
        for i, q in ipairs(quads) do
            Style.Quad(frame.ink[i], frame,
                x + q.x1, y + q.y1, x + q.x2, y + q.y2,
                x + q.x3, y + q.y3, x + q.x4, y + q.y4)
        end
        tail:SetPoint("CENTER", frame, "TOPLEFT", x + 68, -y + 1.2)
    end
    return Place
end

local function DressPaper(frame)
    local art = Style.JOURNAL_ART
    local shadow = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetPoint("TOPLEFT", -9, 4)
    shadow:SetPoint("BOTTOMRIGHT", 9, -12)
    shadow:SetTexture(art.paperShadow)
    shadow:SetAlpha(0.65)

    local bookmark = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bookmark:SetPoint("BOTTOMRIGHT", -21, -10)
    bookmark:SetSize(16, 29)
    bookmark:SetTexture(art.bookmark)

    -- The diary's loose portrait stock has edges on all four sides.
    -- Keep that painted rim at its reading size as the slip grows.
    Style.NinePatch(frame, art.portraitParchment, 12, 12, 1 / 8, 1 / 8, -6)
end

local function BuildPaper()
    local frame = CreateFrame("Frame", "AdventurersDiaryFreshInkFrame", UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
    UI.Scale.OnChange(function()
        frame:SetScale(UI.Scale.For(WIDTH, frame:GetHeight()))
        UI.Toast.AnchorSlip(frame, frame.entranceOffset)
    end)
    frame:Hide()

    DressPaper(frame)
    frame.ink = {}
    frame.placeFlourish = DrawFlourish(frame)

    frame.rubric = Style.Text(frame, FONT.headingRubric)
    frame.title = Style.Text(frame, FONT.titleSmall)
    frame.context = Style.Text(frame, FONT.body)
    frame.open = Style.Link(frame, FONT.strong, function() Open(frame) end)
    frame.open:SetText(L["Open diary entry"])

    local dismiss = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    dismiss:SetSize(30, 30)
    dismiss:SetPoint("TOPRIGHT", -8, -6)
    dismiss:SetScript("OnClick", function() Exit(frame) end)
    Style.Tooltip(dismiss, function() return { { L["Dismiss"], 1, 1, 1 } } end)
    dismiss:Show()
    frame.dismiss = dismiss
    frame.permanent = Style.Lozenge(frame, "ARTWORK", 4, Style.RUBRIC, 2)
    for _, widget in ipairs({ frame, frame.open, dismiss }) do HoldWith(frame, widget) end
    return frame
end

local function TextAt(text, sheet, x, y, width, value)
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -y)
    text:SetWidth(width)
    text:SetText(value)
    text:Show()
    return math.ceil(text:GetStringHeight())
end

local function Fill(frame, notice, view)
    local room = WIDTH - 2 * MARGIN
    local rubric = notice.preview and L["Preview"] or L["A moment kept"]
    local rubricH = TextAt(frame.rubric, frame, MARGIN, RUBRIC_TOP, room - 20, Style.Upper(rubric))
    local titleY = RUBRIC_TOP + rubricH + 14
    local titleH = TextAt(frame.title, frame, MARGIN, titleY, room, view.title)
    local bottom = titleY + titleH
    local hasContext = view.context ~= nil and view.context ~= ""
    frame.context:SetShown(hasContext)
    if hasContext then
        local contextY = bottom + 6
        bottom = contextY + TextAt(frame.context, frame, MARGIN, contextY, room, view.context)
    end

    frame.open:SetShown(not notice.preview)
    if not notice.preview then
        local actionY = bottom + 7
        local linkWidth = math.min(room, frame.open:GetWidth())
        frame.open.label:SetWidth(linkWidth)
        frame.open:SetWidth(linkWidth)
        local actionH = math.max(24, math.ceil(frame.open.label:GetStringHeight()) + 6)
        frame.open:SetHeight(actionH)
        frame.open:SetPoint("TOPLEFT", frame, "TOPLEFT", MARGIN, -actionY)
        bottom = actionY + actionH
    end

    local height = bottom + 17
    frame:SetSize(WIDTH, height)
    frame:SetScale(UI.Scale.For(WIDTH, height))
    frame.placeFlourish(MARGIN, RUBRIC_TOP + rubricH + 4)
    frame.permanent:SetPoint("CENTER", frame, "TOPLEFT", MARGIN - 9, -titleY - 9)
    frame.permanent:SetShown(view.permanent == true)
end

local function Settle(frame, current, age)
    local move = math.min(1, age / SETTLE)
    frame.entranceOffset = -6 * (1 - move) ^ 3
    UI.Toast.AnchorSlip(frame, frame.entranceOffset)
    local travel = math.max(0, math.min(1, (age - INK_START) / (INK_END - INK_START)))
    Ink(frame, age >= FINISH and 1 or travel ^ 0.76)
    if age >= FINISH then frame:SetScript("OnUpdate", nil) end
end

function Slip.Show(notice, view, duration, flat, canPlay, onDone)
    paper = paper or BuildPaper()
    Fill(paper, notice, view)
    paper.entranceOffset = flat and 0 or -6
    UI.Toast.AnchorSlip(paper, paper.entranceOffset)
    Ink(paper, flat and 1 or 0)
    local current = Present(paper, notice, duration, flat, onDone)
    paper:Raise()
    if not flat then
        paper:SetScript("OnUpdate", function(self)
            if self.presentation ~= current or current.flat or current.fading then return end
            Settle(self, current, math.max(0, GetTime() - current.started))
        end)
    end
    Audio.Begin(canPlay)
    if notice.preview then UI.Pad.Opened(paper) end
    return true
end

function Slip.MotionOff()
    local current = paper and paper.presentation
    if not current then return end
    current.flat = true
    if current.fading then Exit(paper); return end
    Settle(paper, current, FINISH)
end

local function BuildInline(journal)
    local frame = CreateFrame("Frame", nil, journal.book)
    local book = UI.Journal.BOOK
    frame:SetFrameLevel(journal.book:GetFrameLevel() + 10)
    frame:SetPoint("TOPRIGHT", journal.book, "TOPRIGHT", -26, -1)
    frame:SetHeight(book.TOP - 2)
    frame:Hide()

    frame.rubric = Style.Text(frame, FONT.headingRubric)
    frame.rubric:SetPoint("LEFT", 0, 0)
    frame.rubric:SetText(L["A moment kept"])
    frame.rubric:Show()
    frame.open = Style.Link(frame, FONT.body, function() Open(frame) end)
    frame.open:SetPoint("LEFT", frame.rubric, "RIGHT", 9, 0)
    frame.open:SetText(L["View"])
    frame.open:Show()
    frame:SetWidth(math.min(book.RIGHT_W, frame.rubric:GetStringWidth() + frame.open:GetWidth() + 9))
    HoldWith(frame, frame.open)
    return frame
end

function Slip.ShowInline(notice, view, duration, onDone)
    if not (UI.JournalShowing() and not notice.preview) then return false end
    inline = inline or BuildInline(UI.JournalFrame())
    Present(inline, notice, duration, true, onDone)
    UI.Pad.Refresh()
    return true
end

function Slip.JournalOpen() return UI.JournalShowing() end

ns.On("SD_JOURNAL_BUILT", function(_, journal)
    journal:HookScript("OnShow", function() ns.Fire("SD_MEMORABLE_JOURNAL_CHANGED") end)
    journal:HookScript("OnHide", function() ns.Fire("SD_MEMORABLE_JOURNAL_CHANGED") end)
end)

UI.Pad.RegisterJoin("memorable", {
    join = function(f, top)
        if not (inline and inline.presentation and inline:IsVisible()) then return end
        if top.host() ~= UI.Journal.journal or (top.layer or 0) > 20 then return end
        UI.Pad.JoinAside(f, "memorable", {
            key = "memorable",
            frame = inline.open,
            words = inline.open.label,
            press = function() Open(inline) end,
            enter = function() Hold(inline, true) end,
            leave = function() Hold(inline, false) end,
            back = function() Exit(inline); return true end,
            legend = function()
                return { { "PAD1", L["Open diary entry"], main = true }, { "PAD2", L["Dismiss"] } }
            end,
        })
    end,
})

UI.Pad.RegisterScope("memorablePreview", {
    layer = 55,
    host = function() return paper end,
    active = function()
        return paper and paper.presentation and paper.presentation.notice.preview and UI.Pad.Owns(paper)
    end,
    build = function(f)
        f:Group("preview", { mode = "list" })
        f:Add("preview", { key = "dismiss", frame = paper.dismiss, ring = true,
            enter = function() Hold(paper, true) end,
            leave = function() Hold(paper, false) end })
    end,
    back = function() Exit(paper); return true end,
    legend = function() return { { "PAD2", L["Dismiss"] } } end,
})
