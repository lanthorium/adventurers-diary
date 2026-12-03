local addonName = ...
local addonPath = "Interface\\AddOns\\" .. addonName .. "\\"
local frame, previews, phaseLabel
local pending, freshRun, currentCheck

local function Say(message)
    DEFAULT_CHAT_FRAME:AddMessage("Diary screenshot test. " .. message)
end

local function Label(parent, text, font, x, y)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetPoint("TOPLEFT", x, y)
    label:SetText(text)
    return label
end

local function BuildFrame()
    local panel = CreateFrame("Frame", "AdventurersDiaryScreenshotProbeFrame", UIParent, "BackdropTemplate")
    panel:SetSize(570, 246)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    panel:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    panel:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
    UISpecialFrames[#UISpecialFrames + 1] = panel:GetName()

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    Label(panel, "Diary screenshot test", "GameFontNormalLarge", 20, -17)
    phaseLabel = Label(panel, "", "GameFontHighlight", 20, -43)

    local control = panel:CreateTexture(nil, "ARTWORK")
    control:SetSize(20, 20)
    control:SetPoint("TOPLEFT", 414, -40)
    control:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    Label(panel, "Control icon", "GameFontHighlightSmall", 440, -45)

    previews = {}
    for index, title in ipairs({ "Original screenshot", "Converted copy" }) do
        local x = 20 + (index - 1) * 274
        Label(panel, title, "GameFontNormal", x, -72)
        local background = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
        background:SetSize(256, 128)
        background:SetPoint("TOPLEFT", x, -91)
        background:SetColorTexture(0.15, 0.15, 0.18, 1)
        local texture = panel:CreateTexture(nil, "ARTWORK")
        texture:SetAllPoints(background)
        local status = Label(panel, "", "GameFontHighlightSmall", x, -225)
        previews[index] = { texture = texture, status = status }
    end
    frame = panel
end

local function Show(run)
    if not frame then BuildFrame() end
    local phase = run.id == freshRun and "Before reload" or "After reload or restart"
    phaseLabel:SetText(phase)
    frame:Show()
    local paths = { "Screenshots\\" .. run.filename, addonPath .. "Imported\\" .. run.id .. ".tga" }
    local accepted = {}
    for index, preview in ipairs(previews) do
        preview.texture:SetTexture(nil)
        accepted[index] = preview.texture:SetTexture(paths[index])
        preview.status:SetText("Checking texture...")
    end

    currentCheck = accepted
    C_Timer.After(1, function()
        if currentCheck ~= accepted then return end
        local results = {}
        for index, preview in ipairs(previews) do
            local status
            if not accepted[index] then
                status = "Texture rejected"
            elseif preview.texture:IsObjectLoaded() then
                status = "Texture loaded"
            else
                status = "Texture accepted, still loading"
            end
            preview.status:SetText(status)
            results[index] = status
        end
        Say(phase .. ". Original: " .. results[1] .. ". Converted: " .. results[2])
    end)
end

local function ReportCapture(request, message)
    if pending ~= request then return end
    pending = nil
    if request.restore then frame:Show() end
    Say(message)
end

local events = CreateFrame("Frame")
events:RegisterEvent("SCREENSHOT_SUCCEEDED")
events:RegisterEvent("SCREENSHOT_FAILED")
events:SetScript("OnEvent", function(_, event)
    if not (pending and pending.started) then return end
    if event == "SCREENSHOT_SUCCEEDED" then
        ReportCapture(pending, "Screenshot saved. Run Prepare-Screenshot.ps1 and select the new file.")
    else
        ReportCapture(pending, "Screenshot failed. Try /sdshot take again.")
    end
end)

local function Capture()
    if pending then
        Say("Waiting for the current screenshot.")
        return
    end
    if type(Screenshot) ~= "function" then
        Say("Screenshot API unavailable. Take a screenshot using WoW's screenshot key.")
        return
    end
    local request = { restore = frame and frame:IsShown() }
    pending = request
    if request.restore then frame:Hide() end
    C_Timer.After(0.2, function()
        request.started = true
        if not pcall(Screenshot) then
            ReportCapture(request, "Screenshot failed. Try WoW's screenshot key.")
        end
        if pending == request then
            C_Timer.After(8, function()
                ReportCapture(request, "Screenshot unconfirmed. Check WoW's Screenshots folder.")
            end)
        end
    end)
end

SLASH_ADVENTURERSDIARYSCREENSHOTPROBE1 = "/sdshot"
SlashCmdList.ADVENTURERSDIARYSCREENSHOTPROBE = function(input)
    input = input:match("^%s*(.-)%s*$")
    if input == "take" then
        Capture()
        return
    end
    if input == "" then
        if AdventurersDiaryScreenshotProbeDB then
            Show(AdventurersDiaryScreenshotProbeDB)
        else
            Say("Use /sdshot take, prepare the image, then paste the command from the converter.")
        end
        return
    end
    local filename, id = input:match("^([%w_.-]+)%s+([a-f0-9]+)$")
    local extension = filename and filename:lower():match("%.([a-z]+)$")
    if not id or #id ~= 12 or (extension ~= "jpg" and extension ~= "jpeg" and extension ~= "png") then
        Say("Use the /sdshot command from Prepare-Screenshot.ps1.")
        return
    end
    if not AdventurersDiaryScreenshotProbeDB or AdventurersDiaryScreenshotProbeDB.id ~= id then
        freshRun = id
    end
    AdventurersDiaryScreenshotProbeDB = { filename = filename, id = id }
    Show(AdventurersDiaryScreenshotProbeDB)
end
