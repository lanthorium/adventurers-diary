local T = ...
local mock, Eq = T.mock, T.Eq

function GetBuildInfo() return "1.60.1", "71139", "Nov 25 2026", 16001 end

local createFrame = CreateFrame
local forbidden
function CreateFrame(kind, ...)
    local frame = createFrame(kind, ...)
    local createTexture = frame.CreateTexture
    function frame:CreateTexture(...)
        local texture = createTexture(self, ...)
        function texture:IsObjectLoaded()
            local path = self:GetTexture()
            if type(path) == "string" and path:match("%.tga$") then return mock.loadedTextures[path] == true end
            return path ~= nil
        end
        return texture
    end
    if kind == "OffScreenFrame" then
        function frame:SetMaxSnapshots()
            mock.fire("ADDON_ACTION_FORBIDDEN", "AdventurersDiary", "OffScreenFrame:SetMaxSnapshots()")
        end
        function frame:TakeSnapshot()
            mock.fire("ADDON_ACTION_FORBIDDEN", "AdventurersDiary", "UNKNOWN()")
            error("forbidden off-screen snapshot")
        end
    end
    return frame
end

local listener = CreateFrame("Frame")
listener:RegisterEvent("ADDON_ACTION_FORBIDDEN")
listener:SetScript("OnEvent", function(_, _, _, action) forbidden = forbidden or action end)

local friend = T.F.Like(T.F.FRIEND, { face = "live face" })
local photos = {}
function SetPortraitTexture(texture, unit)
    local face = mock.units[unit].face
    texture:SetTexture(face)
    local parent = texture:GetParent()
    if parent and (parent.name or ""):match("PortraitExport$") then photos[#photos + 1] = texture end
end
function IsUnitModelReadyForUI(unit)
    return mock.units[unit] and mock.units[unit].face ~= nil
end
local ns = T.Boot()
mock.SetUnit("target", friend)
ns.Characters.ObserveUnit("target")
mock.SetUnit("target", nil)
ns.Diary.Add(friend.guid, { quiet = true })

T.Section("Forever 71139 still displays portraits without taking off-screen snapshots")
ns.UI.ShowJournal(friend.guid, "people")
local header = ns.UI.Journal.journal.profile.header
mock.SetUnit("target", friend)
mock.fire("UNIT_PORTRAIT_UPDATE", "target")
Eq(forbidden, nil, "the portrait update avoids blocked camera setup and capture")
Eq(header.face:GetTexture(), "live face", "the open diary shows the available live portrait")

ns.PersonPortraits.Bind(header.face, friend.guid)
Eq(forbidden, nil, "binding a visible unit also avoids blocked camera setup and capture")
mock.SetUnit("target", nil)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(header.icon:IsShown(), true, "stock art returns when the unit leaves")

local key = "0123456789abcdef"
local imported = "Interface\\AddOns\\AdventurersDiary\\Portraits\\" .. key .. ".tga"
mock.loadedTextures[imported] = true
ns.Diary.Get(friend.guid).portraitKey = key
ns.PersonPortraits.Bind(header.face, friend.guid)
Eq(header.face:GetTexture(), imported, "an archived headshot still works when the unit is gone")

local screenshots = 0
local photographed, photoCount = {}, 0
function Screenshot()
    screenshots = screenshots + 1
    photographed, photoCount = {}, 0
    for _, texture in ipairs(photos) do
        if texture:IsShown() then
            photographed[texture:GetTexture()] = true
            photoCount = photoCount + 1
        end
    end
    photos = {}
end
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 0, "export takes no screenshot without captured portraits")

T.Section("the export photographs visible companions and saves a key after success")
UIParent:SetSize(1280, 720)
local companion = T.F.Like(T.F.GARRICK, { face = "companion's face" })
local stranger = T.F.Like(T.F.STRANGER, { face = "stranger's face" })
mock.SetUnit("target", companion)
mock.SetUnit("focus", friend)
mock.SetUnit("nameplate1", companion)
mock.SetUnit("nameplate2", stranger)
ns.Characters.ObserveUnit("target")
ns.Diary.Add(companion.guid, { unit = "target", quiet = true })
local entry = ns.Diary.Get(companion.guid)

SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 1, "one screenshot is taken for the visible companion")
Eq(photoCount, 1, "multiple tokens for the same companion produce one headshot")
Eq(photographed[companion.face], true, "the sheet draws the companion's actual live face")
Eq(photographed[friend.face], nil, "the sheet skips an existing imported headshot")
Eq(photographed[stranger.face], nil, "the sheet skips someone outside the diary")
Eq(entry.portraitKey, nil, "the screenshot must succeed before the diary links a headshot")
mock.fire("SCREENSHOT_FAILED")
Eq(entry.portraitKey, nil, "a failed screenshot leaves the portrait available for retry")

T.Section("a recycled unit token cannot attach a different face")
mock.SetUnit("nameplate1", nil)
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.SetUnit("target", stranger)
mock.fire("PLAYER_TARGET_CHANGED")
mock.SetUnit("target", companion)
mock.fire("PLAYER_TARGET_CHANGED")
mock.RunTimers()
Eq(screenshots, 1, "the sheet is discarded when a token changes before the screenshot")

SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 2, "the companion can be photographed again")
mock.SetUnit("target", stranger)
mock.fire("PLAYER_TARGET_CHANGED")
mock.SetUnit("target", companion)
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(entry.portraitKey, nil, "a token change during the screenshot cannot link a headshot")

T.Section("an expired screenshot cannot complete a later export")
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 3, "a screenshot is waiting for its result")
mock.RunTimers()
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 3, "another export waits while the old screenshot is finishing")
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(entry.portraitKey, nil, "the expired screenshot result is ignored")

SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
mock.fire("SCREENSHOT_SUCCEEDED")
T.Check(type(entry.portraitKey) == "string" and #entry.portraitKey == 16, "a successful retry links the headshot")
local saved = entry.portraitKey
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 4, "a later export leaves successfully photographed companions alone until import")
Eq(entry.portraitKey, saved, "the companion keeps their first successfully linked headshot")
mock.SetUnit("target", nil)
ns.UI.ShowJournal(companion.guid, "people")
header = ns.UI.Journal.journal.profile.header
local exported = "Interface\\AddOns\\" .. ns.addonName .. "\\Portraits\\" .. entry.portraitKey .. ".tga"
mock.loadedTextures[exported] = true
ns.PersonPortraits.Bind(header.face, companion.guid)
Eq(header.face:GetTexture(), exported, "the imported headshot can be shown after the companion leaves")
Eq(forbidden, nil, "display and export never call the blocked off-screen methods")
