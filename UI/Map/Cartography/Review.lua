-- SPDX-License-Identifier: GPL-3.0-or-later
local _, ns = ...
local C, U = ns.Cartography, ns.UI.Cartography
local L = ns.L
local Style, Pad = ns.Style, ns.UI.Pad
local R = {}
U.Review = R

local CHECKS = {
    { "geometry", L["The streets, canals and landmarks match."] },
    { "position", L["The position mark matches at more than one spot."] },
    { "labels", L["The English labels and the full map extent match."] },
}
local WIDTH, HEIGHT, MARGIN = 600, 576, 30
local MAP_W = WIDTH - 2 * MARGIN
local MAP_Y = 65
local CHECK_TOP, CHECK_GAP = 447, 3

local function Clear(pool)
    pool:Begin()
    pool:Finish()
end

local function Create(parent, pack)
    local view, K = ns.UI.LooseSheet(parent, WIDTH, HEIGHT, {
        straight = true, level = 55, quiet = true, scrim = parent,
    })
    view.tabs, view.checkboxes = {}, {}
    view.checks = {}
    local paint = U.Paint.New(K)
    local tiles, explored = K.Pool("BORDER", 1), K.Pool("BORDER", 2)
    local box = { x = MARGIN, y = MAP_Y, w = MAP_W, h = MAP_W * pack.height / pack.width }

    local title = Style.Text(view.sheet, Style.FONT.page)
    title:SetText(L["Review map artwork"])
    local header = K.Texture("ARTWORK")
    header:SetColorTexture(unpack(Style.STATIONERY.dividing))
    local note = Style.Text(view.sheet, Style.FONT.small)
    local placeholder = Style.Text(view.sheet, Style.FONT.body)
    placeholder:SetJustifyH("CENTER")
    local detail = Style.Text(view.sheet, Style.FONT.small)

    local icon = K.Texture("OVERLAY", 3)
    local native = Style.MapIcon(icon, "sighting")
    local halo, strokes = nil, {}
    if native then
        halo = K.Texture("OVERLAY", 2)
        local paper = Style.PAPER
        Style.Disc(halo, paper[1], paper[2], paper[3], 1)
    else
        for i = 1, 4 do strokes[i] = K.Texture("OVERLAY", 2) end
    end
    local function HideMarker()
        icon:Hide()
        if halo then halo:Hide() end
        for _, stroke in ipairs(strokes) do stroke:Hide() end
    end

    local function DrawMarker(x, y, height)
        local cx, cy = box.x + x * box.w, box.y + y * height
        if native then
            K.Place(halo, cx - 9, cy - 9, 18, 18)
            K.Place(icon, cx - 8, cy - 8, 16, 16)
            halo:Show()
            icon:Show()
            return
        end
        for i, stroke in ipairs(strokes) do
            local ink = i <= 2 and Style.PAPER or Style.RUBRIC
            local h = i <= 2 and 4 or 2
            local turn = i % 2 == 0 and -math.pi / 4 or math.pi / 4
            stroke:SetColorTexture(ink[1], ink[2], ink[3], 1)
            K.Place(stroke, cx - 7, cy - h / 2, 14, h, turn)
            stroke:Show()
        end
    end

    local function Link(text, action)
        local button = K.Link(Style.FONT.small, action)
        button:SetText(text)
        button:Show()
        return button
    end

    local function Close() view:Hide() end
    local close = Link(L["Close"], Close)
    local function Tab(mode, label)
        local button = Link(label, function()
            view.mode, view.message = mode, nil
            view:Refresh()
        end)
        view.tabs[mode] = button
        return button
    end
    local client = Tab("native", L["Client map"])
    local reference = Tab("original", L["Reference art"])

    local function Ready(allowed, x)
        return allowed and x ~= nil and view.checks.nativeViewed and view.checks.referenceViewed
    end
    local checkBottom = CHECK_TOP
    for _, item in ipairs(CHECKS) do
        local key, words = item[1], item[2]
        view.checkboxes[key] = Style.Checkbox(view.sheet, MAP_W, words, function() return view.checks[key] end,
            function(checked)
                view.checks[key], view.message = checked, nil
                view:Refresh()
            end)
        checkBottom = checkBottom + view.checkboxes[key].height + CHECK_GAP
    end
    local actionY = checkBottom + 18
    local detailY = actionY + 23
    K.Reshape(WIDTH, math.max(HEIGHT, detailY + 32))
    K.Fall("cartography", 0)

    local function ReadContext()
        local now = U.Client.Current()
        local allowed, reason = C.Packs.CanReview(pack, now)
        local x, y
        if allowed then x, y = U.Client.Position(now.mapID) end
        return now, allowed, reason, x, y
    end

    view.approve = Style.Link(view.sheet, Style.FONT.strong, function()
        local now, allowed, reason, x = ReadContext()
        if Ready(allowed, x) and view.context and now.signature == view.context.signature then
            local ok, why = C.Store.Bind(pack, now, view.checks)
            view.message = ok and L["Artwork approved for this map and client build."] or U.Reason(why)
        elseif not allowed then
            view.checks = {}
            view.message = U.Reason(reason)
        else
            view.checks = {}
            view.message = L["Compare both maps again with your current position visible."]
        end
        view:Refresh()
    end)
    Style.JournalAction(view.approve, true)
    view.approve:SetText(L["Approve this map artwork"])
    view.forget = Link(L["Forget map approval"], function()
        local now = U.Client.Current()
        if now and view.context and now.signature == view.context.signature then
            local ok = C.Store.Unbind(now.mapID)
            view.message = ok and L["Map approval removed."] or U.Reason("future-or-invalid-settings")
            if ok then view.checks = {} end
        end
        view:Refresh()
    end)

    local function DrawNative(context)
        if not context then return nil end
        local layer, pieces = ns.UI.MapArt.For(context.mapID)
        if not layer or not pieces then return nil end
        tiles:Begin()
        explored:Begin()
        local n, _, loaded = ns.UI.MapArt.Print(layer, pieces, 0, box.x, box.y, box.w, { 1, 1, 1 }, K, tiles, explored)
        tiles:Finish()
        explored:Finish()
        return n > 0 and loaded and box.w * layer.layerHeight / layer.layerWidth or nil
    end

    local function DrawReference()
        local compiled, reason = U.Paint.Compile(pack, { base = "original", commands = {} }, K, box)
        if not compiled then return nil, reason end
        local ok, why = paint:Draw(compiled)
        if not ok then return nil, why end
        return box.h
    end

    local function Draw(now, allowed, reason)
        if not allowed then return nil, reason end
        if view.mode == "native" then
            local ok, height = pcall(DrawNative, now)
            if not ok or not height then Clear(tiles); Clear(explored) end
            return ok and height or nil, "map-unavailable"
        end
        local ok, height, why = pcall(DrawReference)
        if not ok then paint:Clear() end
        return ok and height or nil, ok and why or "draw-error"
    end

    function view:Refresh()
        K.Lay()
        paint:Clear()
        Clear(tiles)
        Clear(explored)
        HideMarker()
        local now, allowed, reason, x, y = ReadContext()
        local oldSignature = self.context and self.context.signature
        if not allowed or oldSignature ~= (now and now.signature) then self.checks = {} end
        self.context = now

        local mapHeight, failure = Draw(now, allowed, reason)
        if mapHeight and x then
            DrawMarker(x, y, mapHeight)
            local checked = self.mode == "native" and "nativeViewed" or "referenceViewed"
            self.checks[checked] = true
        elseif not mapHeight then
            self.checks = {}
        end
        note:SetText(mapHeight and now and now.name or "")
        K.PlaceText(note, MARGIN, MAP_Y + box.h + 12)
        note:SetShown(mapHeight ~= nil)
        placeholder:SetText(mapHeight and "" or U.Reason(failure))
        K.Place(placeholder, MARGIN + 35, MAP_Y + box.h / 2 - 20, MAP_W - 70, 40)
        placeholder:SetShown(mapHeight == nil)

        K.PlaceText(title, MARGIN, 19)
        K.Place(header, MARGIN, 35, MAP_W, 1)
        close:PlaceAt(WIDTH - MARGIN, 19, "RIGHT")
        client:PlaceAt(MARGIN, 43)
        reference:PlaceAt(WIDTH / 2, 43, "CENTER")
        for mode, tab in pairs(self.tabs) do tab:SetCurrent(mode == self.mode) end

        local ready = mapHeight and Ready(allowed, x)
        local allChecked = ready
        local checkY = CHECK_TOP
        for _, item in ipairs(CHECKS) do
            local check = self.checkboxes[item[1]]
            check:SetShown(ready and true or false)
            check:Refresh()
            K.PlaceButton(check, MARGIN, checkY, MAP_W, check.height)
            checkY = checkY + check.height + CHECK_GAP
            allChecked = allChecked and check:GetChecked()
        end
        local approveW, approveH = self.approve:GetWidth(), self.approve:GetHeight()
        K.PlaceButton(self.approve, MARGIN, actionY - approveH / 2, approveW, approveH)
        self.approve:SetShown(allChecked and not C.Store.Get().readOnly or false)
        local binding = now and C.Store.Get().bindings[tostring(now.mapID)]
        self.forget:PlaceAt(WIDTH - MARGIN, actionY, "RIGHT")
        self.forget:SetShown(binding ~= nil and not C.Store.Get().readOnly)

        local hint
        if mapHeight and not ready then
            hint = x and L["Compare both maps. Check the position mark at more than one spot."]
                or L["Your position is unavailable. Try again when the map can show it."]
        end
        detail:SetText(self.message or hint or "")
        K.Place(detail, MARGIN, detailY, MAP_W, 25)
        Pad.Refresh()
    end

    view.onPutAway = Close
    view:HookScript("OnHide", function()
        paint:Clear()
        Clear(tiles)
        Clear(explored)
        HideMarker()
        Pad.Refresh()
    end)
    parent:HookScript("OnHide", Close)
    view:Hide()
    return view
end

Pad.RegisterScope("cartographyReview", {
    layer = 55,
    host = function() return R.view end,
    active = function() return R.view and Pad.Owns(R.view) end,
    build = function(f)
        f:Group("review", { mode = "list" })
        Pad.Controls.Add(f, "review", Pad.Controls.Find(R.view.sheet), { refresh = false })
    end,
    back = function() R.view:Hide(); return true end,
    legend = function(scope)
        local at = scope.focus and scope.focus:Current()
        local away = { "PAD2", L["Put the map away"] }
        if not at then return { away } end
        return { Pad.Controls.Prompt(at), away }
    end,
})

function R.Open()
    if not U.Client.HasArtwork() then
        ns.Print("%s", U.Reason("artwork-unavailable"))
        return
    end
    local parent = ns.UI.Journal.journal
    if not parent or not parent:IsVisible() then
        ns.Print(L["open the diary before reviewing map artwork."])
        return
    end
    local view = R.view
    if not view then
        view = Create(parent, C.Packs.ordered[1])
        R.view = view
    end
    if not view:IsVisible() then
        view.mode = "native"
        view.context, view.checks, view.message = nil, {}, nil
    end
    view:Show()
    view:Refresh()
    Pad.Opened(view)
end

function R.RefreshComparison()
    local view = R.view
    if view and view:IsVisible() then view:Refresh() end
end
