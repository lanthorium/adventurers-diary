local root = "Dev/ScreenshotProbe/AdventurersDiaryScreenshotProbe/"
local probe = assert(loadfile(root .. "AdventurersDiaryScreenshotProbe.lua"))

local function Equal(actual, expected)
    assert(actual == expected, ("expected %s, got %s"):format(tostring(expected), tostring(actual)))
end

local messages, paths, timers = {}, {}, {}
local frameEvents
local function Widget(name)
    local widget = { name = name, shown = true }
    function widget:SetSize() end
    function widget:SetPoint() end
    function widget:GetName() return self.name end
    function widget:SetBackdrop() end
    function widget:SetBackdropColor() end
    function widget:SetAllPoints() end
    function widget:SetFrameStrata() end
    function widget:EnableMouse() end
    function widget:SetJustifyH() end
    function widget:SetText() end
    function widget:SetColorTexture() end
    function widget:Hide() self.shown = false end
    function widget:Show() self.shown = true end
    function widget:IsShown() return self.shown end
    function widget:CreateFontString() return Widget() end
    function widget:CreateTexture() return Widget() end
    function widget:IsObjectLoaded() return true end
    function widget:SetTexture(path)
        if not path then return end
        paths[#paths + 1] = path
        return not path:match("^Screenshots")
    end
    function widget:RegisterEvent() frameEvents = self end
    function widget:SetScript(event, handler) self[event] = handler end
    if name then _G[name] = widget end
    return widget
end

CreateFrame = function(_, name) return Widget(name) end
UIParent = Widget()
UISpecialFrames = {}
SlashCmdList = {}
C_Timer = { After = function(delay, callback) timers[delay] = callback end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) messages[#messages + 1] = text end }

local function CaptureResult(event)
    frameEvents:OnEvent(event)
end

local function OnTimer(delay)
    local callback = assert(timers[delay])
    timers[delay] = nil
    callback()
end

local captures = 0
Screenshot = function()
    captures = captures + 1
    CaptureResult("SCREENSHOT_SUCCEEDED")
end

local function LoadProbe()
    probe("AdventurersDiaryScreenshotProbe")
    return assert(SlashCmdList.ADVENTURERSDIARYSCREENSHOTPROBE)
end

local command = LoadProbe()
command("take")
command("take")
OnTimer(0.2)
Equal(captures, 1)
assert(messages[#messages]:find("Screenshot saved", 1, true))
Equal(#paths, 0)

command("../image.jpg 0123456789ab")
Equal(#paths, 0)
command("WoWScrnShot_112926_143500.jpg 0123456789ab")
OnTimer(1)
Equal(paths[#paths - 1], "Screenshots\\WoWScrnShot_112926_143500.jpg")
Equal(paths[#paths], "Interface\\AddOns\\AdventurersDiaryScreenshotProbe\\Imported\\0123456789ab.tga")
assert(messages[#messages]:find("Before reload", 1, true))

paths = {}
command = LoadProbe()
Equal(#paths, 0)
command("")
OnTimer(1)
Equal(paths[#paths], "Interface\\AddOns\\AdventurersDiaryScreenshotProbe\\Imported\\0123456789ab.tga")
assert(messages[#messages]:find("After reload or restart", 1, true))

Screenshot = function() end
command("take")
OnTimer(0.2)
CaptureResult("SCREENSHOT_FAILED")
assert(messages[#messages]:find("Screenshot failed", 1, true))
command("take")
OnTimer(0.2)
OnTimer(8)
assert(messages[#messages]:find("unconfirmed", 1, true))

print("Screenshot probe capture, fresh paths, retry and reload passed")
