-- Reunion toasts (REU-1 to REU-3).
--
-- When a diary entry joins the user's group, a toast says who, with their
-- tags, when and where you last met, and how often. Core/Roster.lua fires
-- SD_REUNION *before* the join reaches Sessions, so "last met" is the
-- previous meeting rather than the one that is starting now.
--
-- REU-3: the addon's own frame, never Blizzard's alert system. The alert
-- system is shared, secure-adjacent machinery, and a taint there surfaces in
-- somebody else's code.
--
-- The toast is a card from the diary rather than a window: a loose sheet
-- (UI/Paper/Sheet.lua) laid over the game like the first-run slip
-- (UI/Windows/Intro/), with the timeline's rubricated heading, the profile's
-- portrait and name in capitals, and the last meeting in a sentence. It is
-- quiet: no sound and no motion, as it comes during play.
--
-- REU-5: the same toast when a diary entry comes into view (Capture/Nearby.lua),
-- never for someone already in the group.
--
-- Both kinds share one per-person cooldown. Whether a toast is due -- the
-- settings, the cooldown, the stamps it keeps -- is Core/Reunions.lua's.
--
-- This file is the card: its frame, where it lies, its layout and how it is
-- filled (ns.UI.Toast.Build). Its siblings, loaded after it:
--   UI/Windows/Reunion/Words.lua    what the card says (ns.UI.ReunionText)
--                                   and the snapshot it is said from
--   UI/Windows/Reunion/Queue.lua    the queue, "and N more", the combat
--                                   gate, forgetting, and the entry point
--                                   (ns.UI.Reunion, SD_REUNION)
--   UI/Windows/Reunion/Placing.lua  laying a sample card to be dragged
--                                   (ns.UI.PlaceToast and friends)
--
-- What they share is on the module (ns.UI.Toast):
--   .queue               the toasts waiting, oldest first
--   .more, .moreReason   the overflow past the queue's cap, and why
--   .showing             the snapshot on the card now, else nil
--   .shown               which showing that is, a number, for its timers
--   .toast               the card's frame (AdventurersDiaryToastFrame), once built
--   .hovered, .overdue   the mouse on the card, and a card past its time
--                        waiting for it to leave
--   .placing             while the card is being placed: { onDone }. No
--                        toast shows meanwhile
--   .heldDone            an onDone a fight held back, until the fight ends
--   .Build               this file's; .Snapshot Words.lua's; .Dismiss,
--                        .Hover, .Pump, .InCombat Queue.lua's

local addonName, ns = ...

local Style = ns.Style
local FONT = Style.FONT
local L = ns.L

local Toast = {
    queue = {},
    more = 0, moreReason = nil,
    showing = nil,
    toast = nil,
    hovered = false, overdue = false,
    placing = nil,
}
ns.UI.Toast = Toast

-- The card: a slip kept between the diary's leaves, laid over the game near
-- the top of the screen, a little askew, the same way each time for the
-- same person (LooseSheet's Fall). In its own coordinates (x right, y down
-- from its top left): the margin; the middle of the heading's line, its
-- paraph's size and the darkness its rule starts at; the portrait's size
-- and top; how far in the name and the line under it start, beside the
-- portrait; the usual positions of the name, details and story. The story
-- runs under the portrait and prefers a version within two lines. The card
-- grows for longer translations. The margins leave a clear 11
-- pixels or more inside the warning's double rule (WARN_RULE ends 9 in), on
-- every card, so the warning only adds the rule and moves nothing.
local CARD = { w = 320, h = 135, top = -120, margin = 20,
    heading = 26, paraph = 6, rule = 0.40,
    portrait = 40, portraitTop = 36, indent = 70,
    name = 48, about = 67, story = 92, line = 16, lines = 2 }
local SHADOW_ROOM = 30
-- Never folded: kept flat in the book, so no creases and no grime along
-- them, only paper a little uneven and corners curling up off the game.
local CREASE = {
    columns = { 0, 0.1, 0.5, 0.9, 1 }, rows = { 0, 0.5, 1 },
    folds = { columns = {}, rows = {} },
    crumple = 0.8, drift = 0.4, edge = 0.5, wander = 0.03,
    curl = { lift = 3, pull = 1.5 },
}

-- The double rule, printed on the paper so it bends and takes the light
-- with it: how far in from the edge, the outer line's width, the gap, the
-- inner line's width, and how dark the red ink is.
local WARN_RULE = { inset = 4, outer = 2, gap = 2, inner = 1, alpha = 0.85 }

--------------------------------------------------------------------------
-- The card
--------------------------------------------------------------------------

-- Where the card lies (settings.toastAt): its top's offset from the top
-- middle of the screen, in the screen's units, so it stays put across
-- resolutions and diary sizes the way the default does. Nil for the
-- default, CARD.top below the top.
local function Anchor(host, offset)
    local at = ns.Setting("toastAt")
    local x, y = 0, CARD.top
    if type(at) == "table" and type(at.x) == "number" and type(at.y) == "number" then x, y = at.x, at.y end
    -- An offset is measured in the card's own units, which the diary's
    -- size (UI/Kit/Scale.lua) makes larger than the screen's.
    local scale = host:GetScale() or 1
    host:ClearAllPoints()
    host:SetPoint("TOP", UIParent, "TOP", x / scale, y / scale + (offset or 0))
end

-- Fresh Ink's frame begins at the top of the paper. The reunion frame
-- has extra room for its uneven edge and shadow.
function Toast.AnchorSlip(host, offset)
    Anchor(host, (offset or 0) - SHADOW_ROOM)
end

-- Reads back where it was dragged to, keeps that, and anchors it there
-- again. The frame is the screen's child at the diary's size: what it
-- reads of itself is in its own units, the screen's times its scale, and
-- kept in the screen's. Not the client's own record of a frame moved by
-- hand: that one the addon could not move or reset.
local function Remember(host)
    local x, top = host:GetCenter(), host:GetTop()
    local screenX, screenTop = UIParent:GetCenter(), UIParent:GetTop()
    if x and top and screenX and screenTop then
        local scale = host:GetScale() or 1
        ns.db.settings.toastAt = { x = math.floor(x * scale - screenX + 0.5),
            y = math.floor(top * scale - screenTop + 0.5) }
    end
    host:SetUserPlaced(false)
    Anchor(host)
end

-- Moved by `dx`, `dy` px (y up) while it is being placed, without the
-- mouse (the pad's D-pad or stick, UI/Windows/Reunion/Pad.lua): kept as a
-- drag keeps it, and read back where the screen's edge held it.
function Toast.Nudge(dx, dy)
    local host = Toast.toast
    if not (host and Toast.placing) then return end
    local at = ns.Setting("toastAt")
    local x, y = 0, CARD.top
    if type(at) == "table" and type(at.x) == "number" and type(at.y) == "number" then x, y = at.x, at.y end
    ns.db.settings.toastAt = { x = math.floor(x + dx + 0.5), y = math.floor(y + dy + 0.5) }
    Anchor(host)
    Remember(host)
end

local function Build()
    local host = CreateFrame("Frame", "AdventurersDiaryToastFrame", UIParent)
    host:SetSize(CARD.w + 2 * SHADOW_ROOM, CARD.h + 2 * SHADOW_ROOM)
    host.paperHeight = CARD.h
    host:SetFrameStrata("HIGH")
    -- Dragged, it stays on the screen: the card itself, not the margin
    -- left round it for its shadow and turn.
    host:SetMovable(true)
    host:SetClampedToScreen(true)
    host:SetClampRectInsets(SHADOW_ROOM, -SHADOW_ROOM, -SHADOW_ROOM, SHADOW_ROOM)
    -- As large as the diary (UI/Kit/Scale.lua), before it is anchored:
    -- its offset is read at its scale. A new size lays it where it was.
    ns.UI.Scale.Register(host, CARD.w + 2 * SHADOW_ROOM, CARD.h + 2 * SHADOW_ROOM, { place = Anchor })
    Anchor(host)
    host:Hide()

    -- Quiet: a card that comes by itself all evening should not rustle.
    local view, K = ns.UI.LooseSheet(host, CARD.w, CARD.h, { crease = CREASE, quiet = true })
    -- Only the card takes the mouse, not the game around it.
    view:EnableMouse(false)
    local S, M = view.sheet, CARD.margin
    host.view = view

    host.heading = Style.Text(S, FONT.headingRubric)
    host.paraph = K.Texture("ARTWORK", 2)
    host.rule = K.Texture("ARTWORK", 1)
    local R = Style.RUBRIC
    Style.Shade(host.rule, "HORIZONTAL", R[1], R[2], R[3], CARD.rule, 0)

    -- The warning's double rule, cut along the paper's mesh and lit with it.
    local rules = K.Pool("ARTWORK", 0)
    host.rules = rules
    local function Rule(x0, y0, x1, y1)
        local R = Style.RUBRIC
        K.Split(x0, y0, x1, y1, function(a, b, c, d, light)
            local texture = rules:Next()
            texture:SetColorTexture(R[1] * light, R[2] * light, R[3] * light, WARN_RULE.alpha)
            K.Bend(texture, a, b, c, d)
        end)
    end
    local function Box(inset, width, height)
        local x0, y0, x1, y1 = inset, inset, CARD.w - inset, height - inset
        Rule(x0, y0, x1, y0 + width)
        Rule(x0, y1 - width, x1, y1)
        Rule(x0, y0 + width, x0 + width, y1 - width)
        Rule(x1 - width, y0 + width, x1, y1 - width)
    end

    host.portrait = Style.Portrait(S, CARD.portrait)
    host.name = Style.Text(S, FONT.page)
    host.tags = Style.Text(S, FONT.secondary)
    host.relationship = Style.Text(S, FONT.noteWritten)
    host.who = Style.Text(S, FONT.secondary)
    for _, field in ipairs({ host.heading, host.name, host.tags, host.relationship, host.who }) do
        field:SetWordWrap(true)
        field:SetNonSpaceWrap(true)
    end
    host.lines = {}

    -- The whole card is one button: left-click opens them in the journal,
    -- right-click puts it away, and either way the next one comes. While it
    -- is being placed, it is dragged instead.
    local button = CreateFrame("Button", nil, S)
    button:SetFrameLevel(S:GetFrameLevel() + 5)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnClick", function(_, which)
        if Toast.placing then return end
        local snap = Toast.showing
        Toast.Dismiss()
        if which ~= "RightButton" and snap then ns.UI.ShowJournal(snap.guid, nil, snap.at) end
    end)
    button:SetScript("OnDragStart", function()
        if Toast.placing then host:StartMoving() end
    end)
    button:SetScript("OnDragStop", function()
        host:StopMovingOrSizing()
        if Toast.placing then Remember(host) end
    end)
    Style.Tooltip(button, function()
        if Toast.placing then return { { L["Drag to move it"], 1, 1, 1 } } end
        local showing = Toast.showing
        if not showing then return nil end
        return {
            { showing.guid and L["Click to open their page in the diary"] or L["Click to open the diary"], 1, 1, 1 },
            { L["Right-click to put it away"], 0.75, 0.75, 0.75 },
        }
    end, "ANCHOR_BOTTOM", function(_, over) Toast.Hover(over) end)
    host.button = button

    -- Only while it is being placed, on the story's second line: done, or
    -- back where it started.
    host.done = K.Link(FONT.strong, function() Toast.StopPlacing() end)
    host.done:SetText(L["Done"])
    host.reset = K.Link(FONT.body, function()
        ns.db.settings.toastAt = nil
        Anchor(host)
    end)
    host.reset:SetText(L["Put it back"])
    for _, link in ipairs({ host.done, host.reset }) do
        link:SetFrameLevel(button:GetFrameLevel() + 1)
    end

    local function Measure(text, width)
        text:SetSize(width, 0)
        return math.ceil(text:GetStringHeight() or 0) + 2
    end

    local function Place(text, x, y, width, height)
        text:SetShown(height ~= nil)
        if height then K.Place(text, x, y, width, height) end
    end

    -- Escape hides the frame itself while it is being placed.
    host:SetScript("OnHide", function()
        if Toast.placing then Toast.StopPlacing() end
    end)

    function host:Fill(snap)
        local text = ns.UI.ReunionText(snap)
        self.text = text
        local measure = CARD.w - 2 * M
        local room = CARD.w - CARD.indent - M
        self.heading:SetText(Style.Upper(text.heading))
        local headingTop = CARD.heading - CARD.line / 2
        local headingHeight = Measure(self.heading, measure - 13)
        local lift = math.max(0, headingHeight - CARD.line)

        self.name:SetText(Style.Upper(text.name))
        local nameTop = CARD.name - 10 + lift
        local nameHeight = Measure(self.name, room)
        local about = math.max(CARD.about - 8 + lift, nameTop + nameHeight + 2)

        self.tags:SetText(text.tags or "")
        local tagsWidth = math.min(room, K.Width(self.tags) + 2)
        local tagsHeight = text.tags and Measure(self.tags, tagsWidth)
        self.relationship:SetText(text.relationship or "")
        local relationshipTop, relationshipInset = about, CARD.indent
        if tagsHeight then
            if tagsWidth + 10 + K.Width(self.relationship) + 2 <= room then
                relationshipInset = relationshipInset + tagsWidth + 10
            else
                relationshipTop = relationshipTop + tagsHeight + 1
            end
        end
        local relationshipRoom = CARD.w - relationshipInset - M
        local relationshipHeight = text.relationship and Measure(self.relationship, relationshipRoom)

        for _, who in ipairs(text.who or { "" }) do
            self.who:SetText(who)
            if K.Width(self.who) + 2 <= room then break end
        end
        local whoWidth = math.min(room, math.ceil(K.Width(self.who)) + 2)
        local whoHeight = text.who and Measure(self.who, whoWidth)
        local portraitTop = CARD.portraitTop + lift
        local storyTop = math.max(CARD.story - CARD.line / 2 + lift, portraitTop + CARD.portrait + 8,
            nameTop + nameHeight + 8, about + (tagsHeight or whoHeight or 0) + 8,
            relationshipHeight and relationshipTop + relationshipHeight + 8 or 0)

        -- Prefer the fullest story that fits. If even the concise wording is
        -- longer, lay its remaining lines on the same card.
        local most = snap.place and 1 or CARD.lines
        local lines = {}
        for _, story in ipairs(text.stories) do
            lines = K.Wrap(story, measure - 2, FONT.reading)
            if #lines <= most then break end
        end
        local y, rows = storyTop, {}
        for i, line in ipairs(lines) do
            local fs = self.lines[i]
            if not fs then
                fs = Style.Text(S, FONT.reading)
                self.lines[i] = fs
            end
            fs:SetText(line)
            local lineHeight = Measure(fs, measure)
            rows[i] = { top = y, height = lineHeight }
            y = y + lineHeight + 2
        end

        local linkY = math.max(CARD.story + CARD.line + lift, y + 8)
        local resetX = M + K.Width(self.done.label) + 16
        local resetY = linkY
        if resetX + K.Width(self.reset.label) > CARD.w - M then
            resetX, resetY = M, linkY + CARD.line + 4
        end
        local height = math.max(CARD.h, math.ceil((snap.place and resetY or y) + M - 2))
        if height ~= self.paperHeight then
            self.paperHeight = height
            self:SetHeight(height + 60)
            ns.UI.Scale.Resize(self, CARD.w + 2 * SHADOW_ROOM, height + 2 * SHADOW_ROOM)
            K.Reshape(CARD.w, height)
        end

        K.Fall("toast" .. (snap.guid or ""))
        K.Lay()
        K.PlaceButton(button, 0, 0, CARD.w, height)

        rules:Begin()
        if text.warning then
            local W = WARN_RULE
            Box(W.inset, W.outer, height)
            Box(W.inset + W.outer + W.gap, W.inner, height)
        end
        rules:Finish()

        -- The heading: a paraph, red capitals, and a red rule fading out to
        -- the margin.
        K.Place(self.heading, M + 13, headingTop, measure - 13, headingHeight)
        local P = text.warning and Style.RUBRIC or Style.LAPIS
        self.paraph:SetColorTexture(P[1], P[2], P[3], 1)
        K.Place(self.paraph, M + 3, CARD.heading - CARD.paraph / 2, CARD.paraph, CARD.paraph, math.pi / 4)
        -- A heading that fills the line goes without its rule.
        local ruleX = M + 13 + K.Width(self.heading) + 8
        local ruleW = CARD.w - M - ruleX
        self.rule:SetShown(ruleW >= 12)
        if ruleW >= 12 then K.Place(self.rule, ruleX, CARD.heading, ruleW, 1) end

        -- Their portrait, else the diary's own book.
        self.portrait:SetCharacter(snap.record)
        K.Place(self.portrait, M, portraitTop, CARD.portrait, CARD.portrait)
        K.Place(self.name, CARD.indent, nameTop, room, nameHeight)

        Place(self.tags, CARD.indent, about, tagsWidth, tagsHeight)
        Place(self.relationship, relationshipInset, relationshipTop, relationshipRoom, relationshipHeight)
        Place(self.who, CARD.indent, about, whoWidth, whoHeight)

        for i, fs in ipairs(self.lines) do
            local row = rows[i]
            Place(fs, M, row and row.top, measure, row and row.height)
        end

        self.done:SetShown(snap.place == true)
        self.reset:SetShown(snap.place == true)
        if snap.place then
            self.done:PlaceAt(M, linkY)
            self.reset:PlaceAt(resetX, resetY)
        end
    end

    return host
end
Toast.Build = Build
