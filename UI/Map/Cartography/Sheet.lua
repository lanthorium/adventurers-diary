-- SPDX-License-Identifier: GPL-3.0-or-later
-- The People sheet paints the same sighting styles on native or reviewed artwork.
local _, ns = ...
local C, U = ns.Cartography, ns.UI.Cartography
local L = ns.L
local Style = ns.Style

local sheets = setmetatable({}, { __mode = "k" })
U.views = sheets

local function SetStyle(id)
    local ok, reason = C.Store.SetPreferred(id)
    if not ok then ns.Print("%s", U.Reason(reason)) end
    return ok
end
U.SetStyle = SetStyle

function U.NativeStyle(preferred)
    return C.Style(preferred) and preferred or "ivory"
end

local function Clear(pool)
    pool:Begin()
    pool:Finish()
end

local function DrawPlan(paint, prepare, ...)
    local ok, plan, compiled, reason, detail = pcall(prepare, ...)
    if not ok then return nil, "draw-error", tostring(plan) end
    if not plan then return nil, reason, detail end
    local drawn, success, why = pcall(paint.Draw, paint, compiled)
    if drawn and success then return plan end
    paint:Clear()
    if not drawn then return nil, "draw-error", tostring(success) end
    return nil, why
end

local function PrepareReviewed(engine, pack, cells, style, K, box)
    local snapshot, err = C.FromCells(cells, ns.Heat.GRID, pack.width, pack.height)
    if not snapshot or snapshot.ignored > 0 then return nil, nil, "invalid-data", err end
    local plan, compiled, reason = U.Paint.Prepare(engine, pack, snapshot, style, K, box)
    if plan then plan.cellCount = #snapshot.points end
    return plan, compiled, reason
end

function U.Attach(view, K)
    local a = { engine = C.Engine.New(), paint = U.Paint.New(K), original = false }
    view.cartography, sheets[view] = a, a
    local swatches = K.Pool("ARTWORK", 2)
    local status = Style.Text(view.sheet, Style.FONT.small)
    local key = Style.Text(view.sheet, Style.FONT.small)
    local unassigned = Style.Text(view.sheet, Style.FONT.small)

    function a:Draw(cells, box)
        self.reason, self.plan, self.pack, self.style, self.cellCount = nil, nil, nil, nil, nil
        self.cpuMs, self.lastError = nil, nil
        Clear(swatches)
        status:Hide()
        key:Hide()
        unassigned:Hide()
        if #view.maps == 0 then
            self.paint:Clear()
            return
        end
        if self.original then
            self.paint:Clear()
            status:SetText(L["Original artwork"])
            K.PlaceText(status, 30, 48)
            status:Show()
            return
        end

        local start = U.Diagnostics.Clock()
        local preferred = C.Store.Preferred()
        local pack, style, reason = C.Packs.Resolve(U.Client.Context(view.mapID), C.Store.Get(), preferred)
        self.reason = reason
        local plan
        if pack then
            plan, self.reason, self.lastError = DrawPlan(self.paint, PrepareReviewed,
                self.engine, pack, cells, style, K, box)
        end
        if not plan then
            pack, style = nil, U.NativeStyle(preferred)
            local why, err
            plan, why, err = DrawPlan(self.paint, U.Paint.PrepareNative, self.engine, cells, style, K, box, ns.Heat.GRID)
            if not plan then self.reason, self.lastError = why, err or self.lastError end
        end
        if plan then
            self.plan, self.pack, self.style, self.cellCount = plan, pack, style, plan.cellCount
            status:SetText(U.StyleName(style))
        else
            self.paint:Clear()
            status:SetText(L["Sightings could not be drawn for this map."])
        end
        if start then self.cpuMs = U.Diagnostics.Clock() - start end
        K.PlaceText(status, 30, 48)
        status:Show()
    end

    function a:PlaceKey(x, right, y)
        local blocks, pack = self.style == "blocks", self.pack
        local label = L["Weighted sightings (0.7 / 4 / 16+)"]
        if blocks then
            label = pack and L["Sightings in each precinct (1–7 / 8–31 / 32+)"]
                or L["Sightings in each grid cell (1–7 / 8–31 / 32+)"]
        end
        key:SetText(label)
        swatches:Begin()
        for i = 1, 3 do
            local t = swatches:Next()
            if pack then
                local art = pack.assets[blocks and ("block1_" .. i) or (self.style .. i)]
                -- Use the same part of the plate at each level or the whole precinct sprite.
                local sx, sy, w, h = 0, 0, art.w, art.h
                if not blocks then sx, sy, w, h = art.w * 0.63, art.h * 0.72, 14, 14 end
                t:SetTexture(art.path)
                t:SetTexCoord((art.x + sx) / art.pw, (art.x + sx + w) / art.pw,
                    (art.y + sy) / art.ph, (art.y + sy + h) / art.ph)
            else
                local r, g, b, alpha = U.Paint.NativeInk(self.style, i)
                local paper = Style.MAP_BACKGROUND
                if alpha then
                    r, g, b = r * alpha + paper[1] * (1 - alpha), g * alpha + paper[2] * (1 - alpha),
                        b * alpha + paper[3] * (1 - alpha)
                else
                    r, g, b = unpack(paper)
                end
                t:SetColorTexture(r, g, b, 1)
                t:SetTexCoord(0, 1, 0, 1)
            end
            K.Place(t, x + (i - 1) * 11, y - 4.5, 9, 9)
        end
        swatches:Finish()
        local left, width = K.PlaceText(key, x + 38, y)
        key:Show()
        if blocks and pack and self.plan.unassigned > 0 then
            unassigned:SetText(ns.Plural(self.plan.unassigned,
                L["%d sighting outside a clear precinct|%d sightings outside a clear precinct##plural"]))
            local wrapped = left + width + 14 + K.Width(unassigned) + 2 > right
            K.PlaceText(unassigned, wrapped and x or left + width + 14, wrapped and y + 14 or y)
            unassigned:Show()
            return wrapped
        end
    end

    local mapsMenu = view.mapMenu
    function view.mapMenu()
        local previous = mapsMenu()
        return function(owner, root)
            if previous then
                previous(owner, root)
                root:CreateDivider()
            end
            local styles = root:CreateButton(L["Map style"])
            local function AddStyle(id)
                styles:CreateRadio(U.StyleName(id), function() return C.Store.Preferred() == id end, function()
                    local wasOriginal, previous = a.original, C.Store.Preferred()
                    a.original = false
                    if not SetStyle(id) then
                        a.original = wasOriginal
                    elseif wasOriginal and previous == id then
                        view:Refresh()
                    end
                end)
            end
            AddStyle("auto")
            for _, id in ipairs(C.STYLES) do AddStyle(id) end
            if previous then
                root:CreateCheckbox(L["Show original artwork"], function() return a.original end, function()
                    a.original = not a.original
                    view:Refresh()
                end)
            end
            if U.Client.HasArtwork() then
                root:CreateButton(L["Review map artwork"], function() U.Review.Open() end)
            end
            if a.plan and a.style ~= "blocks" then
                root:CreateTitle(L["The smoothing radius is 6% of the map width."])
            elseif a.plan and a.pack then
                root:CreateTitle(L["Cells that straddle precinct borders stay unassigned."])
            elseif not a.plan and not a.original and a.reason then
                root:CreateTitle(L["Sightings could not be drawn for this map."])
            end
        end
    end

    C.Store.Subscribe(view, function(owner)
        if owner:IsVisible() then owner:Refresh() end
    end)
    view:HookScript("OnHide", function()
        a.original = false
        a.paint:Clear()
        Clear(swatches)
    end)
end

local function RefreshMaps()
    for view in pairs(sheets) do
        if view:IsVisible() then view:Refresh() end
    end
    U.Review.RefreshComparison()
end

ns.On("PLAYER_ENTERING_WORLD", RefreshMaps)
ns.On("ZONE_CHANGED_NEW_AREA", RefreshMaps)
pcall(ns.On, "PLAYER_MAP_CHANGED", RefreshMaps)
pcall(ns.On, "MAP_EXPLORATION_UPDATED", RefreshMaps)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "revealMap" then RefreshMaps() end
end)
