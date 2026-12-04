-- /sd portraits makes local contact sheets. The marker under each photo
-- identifies its file without putting names or GUIDs in the screenshot.
local _, ns = ...
local L, Portraits = ns.L, ns.PersonPortraits
local COLS, ROWS = 8, 4
local MARKER_COLS, MAGIC = 12, "ad71"
local SCREENSHOT_WAIT = 8
local frame, tiles, active, pending
local diaryPhotoUntil = 0

function Portraits.RequestDiaryPhoto()
    if active or pending then return "busy" end
    local ok, result = pcall(Screenshot)
    if not ok or result == false then return "unavailable" end
    diaryPhotoUntil = GetTime() + SCREENSHOT_WAIT
    return "requested"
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

local function ScreenshotPending()
    return L["the previous screenshot is still pending. If it does not finish, use /reload before trying again."]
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
    frame:Hide()
    frame:SetScript("OnHide", function()
        if active then
            active = nil
            Portraits.SetExporting(false)
            ns.Print(Interrupted())
        end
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

local function NextSheet(run)
    if active ~= run then return end
    if run.next > #run.items then
        Stop(run.saved > 0 and L["portrait screenshots saved. Import them before starting WoW again."]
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
    while run.next <= #run.items and #sheet < COLS * ROWS do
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
    frame:Show()
    -- Screenshot filenames have second-level timestamps. Give each sheet
    -- a separate second even on clients that do not suffix duplicate names.
    ns.After(run.saved > 0 and 1.2 or 0.2, function()
        if active ~= run then return end
        if not SheetReady(sheet) then
            Stop(Interrupted())
            return
        end
        pending = run
        if not pcall(Screenshot) then
            pending = nil
            Stop(Interrupted())
            return
        end
        ns.After(SCREENSHOT_WAIT, function()
            -- The events have no request ID. Keep waiting for this result
            -- even after the sheet closes, so it cannot complete a retry.
            if pending == run and run.sheet == sheet and active == run then Stop(ScreenshotPending()) end
        end)
    end)
end

ns.On("SCREENSHOT_SUCCEEDED", function()
    local run = pending
    pending = nil
    if not run or active ~= run then return end
    if run.invalid or not SheetReady(run.sheet) then
        Stop(Interrupted())
        return
    end
    for _, item in ipairs(run.sheet) do Portraits.ExportSaved(item) end
    run.saved = run.saved + #run.sheet
    run.sheet = nil
    NextSheet(run)
end)
ns.On("SCREENSHOT_FAILED", function()
    local run = pending
    pending = nil
    if run and active == run then Stop(Interrupted()) end
end)
ns.On("PLAYER_REGEN_DISABLED", function() if active then Stop(Interrupted()) end end)
ns.On("PLAYER_LEAVING_WORLD", function() if active then Stop(Interrupted()) end end)

local function UnitChanged(event, unit)
    local run = active
    if not (run and run.sheet and run.live) then return end
    local removed = event == "NAME_PLATE_UNIT_REMOVED" and ns.Plain(unit)
    if SheetReady(run.sheet, removed) then return end
    if pending == run then
        run.invalid = true
    else
        Stop(Interrupted())
    end
end

for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "GROUP_ROSTER_UPDATE", "NAME_PLATE_UNIT_REMOVED" }) do
    ns.On(event, UnitChanged)
end

function Portraits.Export()
    if active or ns.dbReadOnly then return end
    if pending then
        ns.Print(ScreenshotPending())
        return
    end
    -- Results have no source. Leave room for diary photos to finish without
    -- treating any event or the end of this wait as proof that they did.
    if GetTime() < diaryPhotoUntil then
        ns.Print(L["wait a few seconds after requesting a diary screenshot, then try /sd portraits again."])
        return
    end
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
    for _, item in ipairs(items) do item.key = item.key or Key() end
    active = { items = items, next = 1, saved = 0, live = live, emptyText = emptyText }
    Portraits.SetExporting(true)
    NextSheet(active)
end
