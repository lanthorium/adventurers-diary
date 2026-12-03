local T = ...
local mock, Eq = T.mock, T.Eq

function GetBuildInfo() return "1.60.1", "71139", "Nov 25 2026", 16001 end

local createFrame = CreateFrame
local forbidden
function CreateFrame(kind, ...)
    local frame = createFrame(kind, ...)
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
function SetPortraitTexture(texture, unit) texture:SetTexture(mock.units[unit].face) end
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
function Screenshot() screenshots = screenshots + 1 end
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 0, "export takes no screenshot without captured portraits")
