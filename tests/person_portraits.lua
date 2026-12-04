local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local friend = T.F.Like(T.F.FRIEND, { face = "first face" })
local stranger = T.F.Like(T.F.STRANGER, { face = "another face" })
local snapshotsAvailable = true

-- Stand-ins for the engine's unit portrait renderer and off-screen snapshots.
local createFrame = CreateFrame
function CreateFrame(kind, ...)
    local frame = createFrame(kind, ...)
    local createTexture = frame.CreateTexture
    local source
    function frame:CreateTexture(...)
        local texture = createTexture(self, ...)
        function texture:IsObjectLoaded()
            local path = self:GetTexture()
            if type(path) == "string" and path:match("%.tga$") then return mock.loadedTextures[path] == true end
            return path ~= nil
        end
        source = texture
        return texture
    end
    if kind ~= "OffScreenFrame" then return frame end
    local snapshots, last = {}, 0
    function frame:SetMaxSnapshots() end
    function frame:TakeSnapshot()
        if not snapshotsAvailable then return nil end
        last = last + 1
        snapshots[last] = source:GetTexture()
        return last
    end
    function frame:IsSnapshotValid(id) return snapshots[id] ~= nil end
    function frame:ApplySnapshot(texture, id)
        texture:SetTexture(snapshots[id])
        return snapshots[id] ~= nil
    end
    return frame
end
function IsUnitModelReadyForUI(unit)
    local player = mock.units[unit]
    return player and type(player.face) == "string"
end
function SetPortraitTexture(texture, unit)
    texture:SetTexture(mock.units[unit].face)
end

local function Add(unit, player)
    mock.SetUnit(unit, player)
    ns.Characters.ObserveUnit(unit)
    mock.SetUnit(unit, nil)
    ns.Diary.Add(player.guid, { quiet = true })
end
local function Open(player)
    ns.UI.ShowJournal(player.guid, "people")
    return ns.UI.Journal.journal.profile.header
end

T.Section("the first clear in-game portrait follows the person after the encounter")
Add("target", friend)
Add("focus", stranger)
local header = Open(friend)
Check(header.icon.recorded.calls.SetAtlas or header.icon:GetTexture(), "the heading starts with a generic portrait")
mock.SetUnit("target", T.F.Like(friend, { face = false }))
mock.fire("PLAYER_TARGET_CHANGED")
Check(not header.face or not header.face:IsShown(), "a model that has not loaded keeps the generic portrait")
mock.SetUnit("target", friend)
mock.fire("UNIT_PORTRAIT_UPDATE", "target")
Eq(header.face and header.face:GetTexture(), "first face", "the open heading uses the actual face as soon as it is ready")
Eq(header.face:IsShown(), true, "the rendered face is visible")
Eq(header.icon:IsShown(), false, "the stock portrait is covered by the real face")
mock.SetUnit("target", T.F.Like(friend, { face = "changed appearance" }))
mock.fire("PLAYER_TARGET_CHANGED")
mock.SetUnit("target", nil)
header = Open(stranger)
Eq(header.face:IsShown(), false, "switching people does not show the previous face")
header = Open(friend)
Eq(header.face:GetTexture(), "first face", "the first portrait remains after the player leaves or changes appearance")
Eq(header.face:IsShown(), true, "the first portrait is visible when reopened")

ns.Characters.Forget(friend.guid)
Eq(header.face:IsShown(), false, "forgetting a person clears any portrait already in view")

T.Section("encountering a saved companion captures their face before the book is open")
mock.SetUnit("nameplate1", stranger)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
mock.SetUnit("nameplate1", nil)
header = Open(stranger)
Eq(header.face:GetTexture(), "another face", "a nearby encounter works even when only their nameplate is available")
Eq(header.face:IsShown(), true, "the face stays available when reading about the encounter later")

T.Section("saved companions can keep their portrait beyond the session")
UIParent:SetSize(1280, 720)
local screenshots = 0
function Screenshot() screenshots = screenshots + 1 end
local entry = ns.Diary.Get(stranger.guid)
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, 1, "the command captures a contact sheet of the ready portraits")
SlashCmdList.ADVENTURERSDIARY("mark photo")
Eq(screenshots, 1, "marking a photo during a portrait export does not capture the sheet again")
Check(ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)[1].photoMark,
    "the deliberate mark is available while the portrait is pending")
Eq(entry.portraitKey, nil, "the entry has no archive reference until the screenshot succeeds")
mock.fire("SCREENSHOT_FAILED")
Eq(entry.portraitKey, nil, "a failed screenshot does not assign an archive reference")
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
mock.fire("SCREENSHOT_SUCCEEDED")
local key = entry.portraitKey
Check(type(key) == "string" and #key == 16, "a successful screenshot assigns the entry an opaque portrait key")
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(entry.portraitKey, key, "retrying an unimported photo keeps the original key")
local imported = "Interface\\AddOns\\AdventurersDiary\\Portraits\\" .. key .. ".tga"
mock.loadedTextures[imported] = true
header = Open(stranger)
Eq(header.face:GetTexture(), imported, "the archived portrait is preferred to the session snapshot")
mock.loadedTextures[imported] = nil

T.Section("the live face is available when the engine cannot store a snapshot")
local companion = T.F.Like(T.F.GARRICK, { face = "live face" })
Add("target", companion)
header = Open(companion)
snapshotsAvailable = false
mock.SetUnit("nameplate1", companion)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(header.face:GetTexture(), "live face", "the open header still uses a visible face")
mock.SetUnit("nameplate1", nil)
mock.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
Eq(header.face:IsShown(), false, "the open header drops a live-only face when the unit leaves")
Open(stranger)
header = Open(companion)
Eq(header.face:IsShown(), false, "the stock portrait returns if no snapshot was available")

T.Section("a portrait cache eviction returns the open page to stock art")
snapshotsAvailable = true
header = Open(stranger)
for i = 1, 128 do
    local other = T.F.Like(friend, { guid = ("Player-4620-1000%04d"):format(i) })
    Add("target", other)
    mock.SetUnit("nameplate1", other)
    mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    mock.SetUnit("nameplate1", nil)
end
Eq(header.face:IsShown(), false, "a recycled snapshot is never shown under someone else's name")
Eq(header.icon:IsShown(), true, "the open page gets the stock portrait on eviction")

T.Section("one export covers more than one sheet of saved companions")
local before = screenshots
SlashCmdList.ADVENTURERSDIARY("portraits")
for sheet = 1, 4 do
    mock.RunTimers()
    Eq(screenshots, before + sheet, "each group of 32 portraits gets a screenshot")
    mock.fire("SCREENSHOT_SUCCEEDED")
end
mock.RunTimers()
Eq(screenshots, before + 4, "export stops after the last sheet")
local keys, count = {}, 0
for guid, person in ns.Diary.Each() do
    if guid ~= stranger.guid and person.portraitKey then
        keys[person.portraitKey] = true
        count = count + 1
    end
end
Eq(count, 128, "each person with a snapshot has an archive reference")
Eq(ns.CountKeys(keys), count, "entries do not share image files")

T.Section("saved portrait references survive logout without a unit or session snapshot")
mock.fire("PLAYER_LOGOUT")
ns.InitDB()
Eq(ns.Diary.Get(stranger.guid).portraitKey, key, "opening SavedVariables restores the portrait key")
mock.loadedTextures[imported] = true
header = Open(stranger)
Eq(header.face:GetTexture(), imported, "the stored archive shows the portrait after the snapshot is gone")
ns.Diary.Remove(stranger.guid, "keep")
Add("target", stranger)
header = Open(stranger)
Eq(header.face:IsShown(), false, "re-adding a removed entry does not reattach an old portrait file")

T.Section("adding a person in sight captures the face at that encounter")
local newPerson = T.F.Like(friend, { face = "seen when added" })
mock.SetUnit("target", newPerson)
ns.Diary.Add(newPerson.guid, { unit = "target", quiet = true })
mock.SetUnit("target", nil)
header = Open(newPerson)
Eq(header.face:GetTexture(), "seen when added", "an entry added in person carries the first clear headshot")

T.Section("late diary photo results during the handoff cannot complete or cancel a portrait export")
local beforePhoto, at = screenshots, GetTime()
local photoEntry = ns.Diary.Get(newPerson.guid)
mock.monotonic = at
SlashCmdList.ADVENTURERSDIARY("mark photo")
AdventurersDiary_MarkPhoto()
mock.monotonic = at + 7
AdventurersDiary_MarkPhoto()
mock.monotonic = at + 8
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(photoEntry.portraitKey, nil, "the first delayed photo result cannot assign a portrait key")
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
mock.fire("SCREENSHOT_FAILED")
Eq(screenshots, beforePhoto + 3, "rapid photos are requested and no portrait request starts during the hold")

mock.monotonic = at + 15
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, beforePhoto + 4, "the handoff expires without requiring a reload")
mock.fire("SCREENSHOT_SUCCEEDED")
Check(photoEntry.portraitKey, "the portrait's own result completes the export normally")

T.Section("a missing photo result or rejected request does not lock portrait exports")
local takeScreenshot = Screenshot
SlashCmdList.ADVENTURERSDIARY("mark photo")
mock.monotonic = mock.monotonic + 8
Screenshot = function() return false end
SlashCmdList.ADVENTURERSDIARY("mark photo")
Screenshot = function() error("synthetic screenshot call failure") end
SlashCmdList.ADVENTURERSDIARY("mark photo")
Screenshot = takeScreenshot
local beforeRetry = screenshots
SlashCmdList.ADVENTURERSDIARY("portraits")
mock.RunTimers()
Eq(screenshots, beforeRetry + 1, "an expired hold and rejected calls allow an immediate portrait retry")
mock.fire("SCREENSHOT_FAILED")
