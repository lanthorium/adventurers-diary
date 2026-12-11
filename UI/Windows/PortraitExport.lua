-- /sd portraits makes local contact sheets. The marker under each photo
-- identifies its file without putting names or GUIDs in the screenshot.
local _, ns = ...
local L, Fmt, Portraits, Pad, Style = ns.L, ns.Fmt, ns.PersonPortraits, ns.UI.Pad, ns.Style
local COLS, ROWS = 8, 4
local MARKER_COLS, MAGIC = 12, "ad71"
local frame, tiles, active
local NextSheet, TakeScreenshot, Advance
local lastRequest

local function RequestScreenshot()
    local ok, result = pcall(Screenshot)
    if not ok or result == false then return false end
    lastRequest = GetTime()
    return true
end

function Portraits.RequestDiaryPhoto()
    if active then return "busy" end
    return RequestScreenshot() and "requested" or "unavailable"
end

local function Key()
    return ("%04x%04x%04x%04x"):format(math.random(0, 65535), math.random(0, 65535),
        math.random(0, 65535), math.random(0, 65535))
end

local function Marker(key)
    local data, check = MAGIC .. key, 0
    for i = 1, #data do check = (check * 31 + data:byte(i)) % 65521 end
    return data .. ("%04x"):format(check)
end

local function Box(texture, x, y, w, h)
    texture:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
    texture:SetSize(w, h)
end

local function Stop(text)
    local run = active
    active = nil
    Portraits.SetExporting(false)
    if frame then frame:Hide() end
    if run and text then ns.Print(text) end
end

local function Interrupted()
    return L["portrait export stopped. Use /sd portraits to try again."]
end

local function SheetReady(sheet, removed)
    for _, item in ipairs(sheet) do
        if (removed and item.unit == removed) or not Portraits.ExportValid(item) then return false end
    end
    return true
end

local function MakeFrame()
    frame = CreateFrame("Frame", "AdventurersDiaryPortraitExport", UIParent)
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("TOOLTIP")
    frame:EnableMouse(true)
    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(frame)
    background:SetColorTexture(0.08, 0.07, 0.06, 1)
    local footer = CreateFrame("Frame", nil, frame)
    frame.footer = footer
    Style.JournalSheet(footer)
    ns.On("SD_PAPER_CHANGED", function() footer:ApplyGrain() end)
    footer.hint = Style.Text(footer, Style.FONT.body)
    footer.hint:SetJustifyH("CENTER")
    footer.hint:SetWordWrap(true)
    footer.hint:Show()
    footer:Show()
    local function Button(action, primary)
        local button = Style.Link(footer, Style.FONT.strong, action)
        if primary then Style.JournalAction(button, true) end
        button.label:ClearAllPoints()
        button.label:SetPoint("LEFT", 6, 0)
        button.label:SetPoint("RIGHT", -6, 0)
        button.label:SetJustifyH("CENTER")
        button.label:SetWordWrap(false)
        button:HookScript("OnEnable", function(self) self:SetAlpha(1) end)
        button:HookScript("OnDisable", function(self) self:SetAlpha(0.5) end)
        button:Show()
        return button
    end
    frame.capture = Button(function() TakeScreenshot() end, true)
    frame.capture:SetText(L["Take screenshot"])
    frame.advance = Button(function() Advance() end, true)
    frame.close = Button(function() Stop() end)
    frame.close:SetText(L["Close"])
    frame:Hide()
    frame:SetScript("OnHide", function()
        if active then
            active = nil
            Portraits.SetExporting(false)
            ns.Print(Interrupted())
        end
        Pad.Refresh()
    end)
    UISpecialFrames[#UISpecialFrames + 1] = "AdventurersDiaryPortraitExport"
    tiles = {}
end

local function Tile(index, item, w, h)
    local tile = tiles[index]
    if not tile then
        tile = { photo = frame:CreateTexture(nil, "ARTWORK"), marker = {} }
        tiles[index] = tile
    end
    if not Portraits.ExportImage(tile.photo, item) then return false end

    local x, y = ((index - 1) % COLS) * w, math.floor((index - 1) / COLS) * h
    local size = math.min(w * 0.86, h * 0.65)
    Box(tile.photo, x + (w - size) / 2, y + h * 0.04, size, size)
    tile.photo:Show()
    local marker = Marker(item.key)
    for i = 1, #marker do
        local texture = tile.marker[i]
        if not texture then
            texture = frame:CreateTexture(nil, "ARTWORK")
            tile.marker[i] = texture
        end
        local digit = tonumber(marker:sub(i, i), 16)
        local col, row = (i - 1) % MARKER_COLS, math.floor((i - 1) / MARKER_COLS)
        Box(texture, x + w * (0.05 + col * 0.075), y + h * (0.74 + row * 0.11), w * 0.075, h * 0.11)
        texture:SetColorTexture((16 + math.floor(digit / 4) * 74) / 255, (16 + digit % 4 * 74) / 255, 128 / 255, 1)
        texture:Show()
    end
    return true
end

local function SheetControls(run, message)
    frame.footer.hint:SetText(message)
    frame.advance:SetText(run.next <= #run.items and L["Next sheet"] or L["Done"])
    frame.advance:SetWidth(frame.capture:GetWidth())
    if run.requested and not run.requesting then frame.advance:Enable() else frame.advance:Disable() end
    Pad.Refresh()
end

NextSheet = function(run)
    if active ~= run then return end
    if run.next > #run.items then
        Stop(run.prepared and L["check your Screenshots folder. Run Import-Portraits.ps1 after exiting WoW."]
            or run.emptyText)
        return
    end
    if not frame then MakeFrame() end
    for _, tile in ipairs(tiles) do
        tile.photo:Hide()
        for _, texture in ipairs(tile.marker) do texture:Hide() end
    end
    local sheet = {}
    local w, h = UIParent:GetWidth() / COLS, UIParent:GetHeight() / ROWS
    if w <= 0 or h <= 0 then
        Stop(Interrupted())
        return
    end
    -- Keep the controls outside the image crops in the importer's grid.
    local portraitRows = h >= 84 and ROWS - 1 or ROWS - 2
    while run.next <= #run.items and #sheet < COLS * portraitRows do
        local item = run.items[run.next]
        run.next = run.next + 1
        if Tile(#sheet + 1, item, w, h) then sheet[#sheet + 1] = item end
    end
    if #sheet == 0 then
        NextSheet(run)
        return
    end

    if GameTooltip then GameTooltip:Hide() end
    run.sheet = sheet
    run.requested = nil
    local footer = frame.footer
    local footerHeight = h * (ROWS - portraitRows)
    footer:ClearAllPoints()
    footer:SetPoint("BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(footerHeight)
    local buttonWidth = math.min(200, (w * COLS - 48) / 3)
    local buttonY = math.max(8, (footerHeight - 66) / 2)
    for i, button in ipairs({ frame.capture, frame.advance, frame.close }) do
        button:ClearAllPoints()
        button:SetPoint("BOTTOM", footer, "BOTTOM", (i - 2) * (buttonWidth + 12), buttonY)
        button:SetSize(buttonWidth, 32)
    end
    footer.hint:ClearAllPoints()
    footer.hint:SetPoint("BOTTOMLEFT", footer, "BOTTOMLEFT", 12, buttonY + 40)
    footer.hint:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -12, buttonY + 40)
    SheetControls(run, L["Take a screenshot of this sheet before continuing."])
    frame:Show()
end

TakeScreenshot = function()
    local run = active
    if not run or run.requesting then return end
    local sheet = run.sheet
    run.requesting = true
    frame.advance:Disable()
    -- Let the sheet render. Space requests to protect second-resolution
    -- filenames. Neither the delay nor any result event confirms a file.
    local delay = lastRequest and math.max(0, lastRequest + 1.2 - GetTime()) or 0
    ns.After(delay, function()
        if active ~= run or run.sheet ~= sheet then return end
        if not SheetReady(sheet) then
            Stop(Interrupted())
            return
        end
        local requested = RequestScreenshot()
        if active ~= run then return end
        run.requesting = nil
        if not requested then
            SheetControls(run, L["Couldn’t request a screenshot. Try again."])
            return
        end
        run.requested = true
        SheetControls(run, Fmt(L["Screenshot requested. Check your Screenshots folder, then choose %s to keep this sheet for import."],
            frame.advance:GetText()))
    end)
end

Advance = function()
    local run = active
    if not run or not run.requested or run.requesting then return end
    if not SheetReady(run.sheet) then
        Stop(Interrupted())
        return
    end
    -- Only queue the displayed keys for lookup. The archive is confirmed
    -- when the imported texture itself loads.
    for _, item in ipairs(run.sheet) do Portraits.RegisterExport(item) end
    run.prepared = true
    NextSheet(run)
end

Pad.RegisterScope("portraitExport", {
    layer = 44, host = function() return frame end,
    active = function() return active and Pad.Owns(frame) end,
    build = function(f)
        f:Group("controls", { mode = "spatial" })
        f:Add("controls", { key = "capture", frame = frame.capture, plain = true })
        f:Add("controls", { key = "advance", frame = frame.advance, plain = true,
            available = function() return active and active.requested and not active.requesting end })
        f:Add("controls", { key = "close", frame = frame.close, plain = true })
    end,
    back = function() Stop(); return true end,
})

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_LEAVING_WORLD", "ZONE_CHANGED_NEW_AREA", "DISPLAY_SIZE_CHANGED" }) do
    ns.On(event, function() if active then Stop(Interrupted()) end end)
end

local function UnitChanged(event, unit)
    local run = active
    if not (run and run.sheet and run.live) then return end
    local removed = event == "NAME_PLATE_UNIT_REMOVED" and ns.Plain(unit)
    if not SheetReady(run.sheet, removed) then Stop(Interrupted()) end
end

for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "GROUP_ROSTER_UPDATE", "NAME_PLATE_UNIT_REMOVED" }) do
    ns.On(event, UnitChanged)
end

local function BeginExport(items, live, emptyText)
    if active or ns.dbReadOnly or (InCombatLockdown and InCombatLockdown()) then return end
    for _, item in ipairs(items) do item.key = item.key or Key() end
    active = { items = items, next = 1, live = live, emptyText = emptyText }
    Portraits.SetExporting(true)
    NextSheet(active)
    if active then Pad.Opened(frame) end
end

function Portraits.Export()
    if active or ns.dbReadOnly then return end
    if type(Screenshot) ~= "function" then
        ns.Print(L["screenshot unavailable."])
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print(L["export portraits after combat."])
        return
    end
    if GetCVar and GetCVar("screenshotFormat") == "tga" then
        ns.Print(L["use JPG or PNG screenshots to export portraits."])
        return
    end
    local items, live = Portraits.Exportable()
    local emptyText = live and L["no headshots are ready. Target a nearby person in your diary and try /sd portraits again."]
        or L["no portraits are ready to export."]
    if #items == 0 then
        ns.Print(emptyText)
        return
    end
    for _, item in ipairs(items) do
        if item.replaceKey then
            ns.UI.Dialog.Confirm(
                L["Import your existing screenshots first to keep both attempts. Continuing will replace the newer unimported attempt for portraits you have tried twice."],
                function() BeginExport(items, live, emptyText) end, L["Continue"])
            return
        end
    end
    BeginExport(items, live, emptyText)
end
