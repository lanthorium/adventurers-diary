local T = ...
local mock, Eq = T.mock, T.Eq

function GetBuildInfo() return "1.60.1", "71309", "Dec 5 2026", 16001 end

local createFrame = CreateFrame
local forbidden
local cameras = 0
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
        cameras = cameras + 1
        function frame:SetMaxSnapshots() end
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

T.Section("nearby encounters on Forever 71309 avoid the forbidden portrait snapshot")
mock.SetUnit("nameplate1", friend)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(forbidden, nil, "a nearby companion does not trigger a forbidden snapshot")
Eq(ns.db.meta.nearbySeen[friend.guid], ns.Now(), "the nearby encounter is still recorded")
mock.SetUnit("nameplate1", nil)
mock.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")

T.Section("the diary still displays live and imported portraits")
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
local legacy = ns.Diary.Get(friend.guid)
legacy.portraitKey = key
legacy.portraitExportKeys = { "fedcba9876543210" }
local loaded = header.face.IsObjectLoaded
header.face.IsObjectLoaded = false
ns.PersonPortraits.Bind(header.face, friend.guid)
Eq(header.face:GetTexture(), imported, "an archived headshot still works when the unit is gone")
Eq(legacy.portraitExportKeys[1], "fedcba9876543210", "the legacy display fallback preserves pending references")
header.face.IsObjectLoaded = loaded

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

T.Section("the sheet photographs visible companions and awaits explicit advance")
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
local sheet = AdventurersDiaryPortraitExport
sheet.capture:Click()
mock.RunTimers()
Eq(screenshots, 1, "one screenshot is requested for the visible companion")
Eq(photoCount, 1, "multiple tokens for the same companion produce one headshot")
Eq(photographed[companion.face], true, "the sheet draws the companion's actual live face")
Eq(photographed[friend.face], nil, "the sheet skips an existing imported headshot")
Eq(photographed[stranger.face], nil, "the sheet skips someone outside the diary")
mock.fire("SCREENSHOT_FAILED")
Eq(sheet:IsShown(), true, "an anonymous failure leaves the sheet available")
sheet.advance:Click()
Eq(entry.portraitKey, nil, "advance associates a candidate without confirming the image")
local first = entry.portraitExportKeys[1]
T.Check(type(first) == "string" and #first == 16, "a completed sheet has a content key")

T.Section("a recycled token or combat or zone interruption leaves earlier candidates available")
mock.SetUnit("nameplate1", nil)
SlashCmdList.ADVENTURERSDIARY("portraits")
sheet.capture:Click()
mock.SetUnit("target", stranger)
mock.fire("PLAYER_TARGET_CHANGED")
mock.SetUnit("target", companion)
mock.fire("PLAYER_TARGET_CHANGED")
mock.RunTimers()
Eq(screenshots, 1, "a token change cancels a screenshot queued for rendering")
Eq(sheet:IsShown(), false, "the invalid sheet closes")

SlashCmdList.ADVENTURERSDIARY("portraits")
sheet.capture:Click()
mock.RunTimers()
Eq(screenshots, 2, "the companion can be photographed again")
mock.SetUnit("target", stranger)
mock.fire("PLAYER_TARGET_CHANGED")
mock.SetUnit("target", companion)
mock.fire("PLAYER_TARGET_CHANGED")
mock.fire("SCREENSHOT_SUCCEEDED")
sheet.advance:Click()
Eq(#entry.portraitExportKeys, 1, "a token change after a request cannot register the invalid sheet")

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_LEAVING_WORLD", "ZONE_CHANGED_NEW_AREA", "DISPLAY_SIZE_CHANGED" }) do
    SlashCmdList.ADVENTURERSDIARY("portraits")
    sheet.capture:Click()
    mock.fire(event)
    mock.RunTimers()
    Eq(sheet:IsShown(), false, "the interruption closes the sheet")
    Eq(screenshots, 2, "the closed sheet's queued action cannot take a screenshot")
    Eq(entry.portraitExportKeys[1], first, "interruption preserves the earlier candidate")
end

T.Section("an imported file confirms only its own candidate across retries")
SlashCmdList.ADVENTURERSDIARY("portraits")
sheet.capture:Click()
mock.RunTimers()
sheet.advance:Click()
Eq(screenshots, 3, "a retry works with no event from the previous request")
Eq(#entry.portraitExportKeys, 2, "a second valid attempt does not replace the first")
Eq(entry.portraitKey, nil, "neither candidate is confirmed without an imported file")
local second = entry.portraitExportKeys[2]
SlashCmdList.ADVENTURERSDIARY("portraits")
Eq(sheet:IsShown(), false, "another live attempt requires permission to replace a candidate")
local confirm = mock.popups[#mock.popups]
Eq(confirm.which, "ADVENTURERS_DIARY_CONFIRM", "the player can keep both references")
mock.AnswerPopup("cancel")
Eq(entry.portraitExportKeys[2], second, "cancel keeps the newer candidate")
SlashCmdList.ADVENTURERSDIARY("portraits")
T.Check(mock.AnswerPopup("accept"), "the player can explicitly retry")
sheet.capture:Click()
mock.RunTimers()
sheet.advance:Click()
Eq(#entry.portraitExportKeys, 2, "repeated live retries keep the lookup bounded")
Eq(entry.portraitExportKeys[1], first, "replacement preserves the earlier recoverable attempt")
T.Check(entry.portraitExportKeys[2] ~= second, "only the agreed candidate is replaced")

mock.fire("PLAYER_LOGOUT")
ns.InitDB()
entry = ns.Diary.Get(companion.guid)
Eq(entry.portraitExportKeys[1], first, "the candidate survives reopening SavedVariables for import")
mock.SetUnit("target", nil)
ns.UI.ShowJournal(companion.guid, "people")
header = ns.UI.Journal.journal.profile.header
local exported = "Interface\\AddOns\\" .. ns.addonName .. "\\Portraits\\" .. first .. ".tga"
mock.loadedTextures[exported] = true
local isLoaded = header.face.IsObjectLoaded
header.face.IsObjectLoaded = false
ns.PersonPortraits.Bind(header.face, companion.guid)
Eq(entry.portraitKey, nil, "SetTexture accepting the path is insufficient to confirm a candidate")
header.face.IsObjectLoaded = isLoaded
ns.dbReadOnly = true
ns.PersonPortraits.Bind(header.face, companion.guid)
Eq(header.face:GetTexture(), exported, "read-only diaries can still display an imported candidate")
Eq(entry.portraitKey, nil, "read-only archive lookup leaves the confirmed key untouched")
Eq(entry.portraitExportKeys[1], first, "read-only archive lookup preserves the candidate")
ns.dbReadOnly = nil
ns.PersonPortraits.Bind(header.face, companion.guid)
Eq(header.face:GetTexture(), exported, "the earlier imported headshot is shown after the companion leaves")
Eq(entry.portraitKey, first, "the loaded import confirms the earlier candidate")
Eq(entry.portraitExportKeys, nil, "the now-confirmed archive retires unresolved candidates")
Eq(forbidden, nil, "display and export never call the blocked off-screen methods")
Eq(cameras, 0, "the Forever path never creates an off-screen camera")
