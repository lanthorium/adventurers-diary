local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
function GetBuildInfo() return "12.1.5", "99999", "", 120105 end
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

T.Section("anonymous results cannot claim or cancel a sheet, even long after a diary photo")
UIParent:SetSize(1280, 720)
local screenshots = 0
local function Capture() screenshots = screenshots + 1 end
Screenshot = Capture
local entry = ns.Diary.Get(stranger.guid)
AdventurersDiary_MarkPhoto()
mock.monotonic = GetTime() + 60
SlashCmdList.ADVENTURERSDIARY("portraits")
local sheet = AdventurersDiaryPortraitExport
Check(sheet:IsShown(), "the command opens the portrait sheet")
sheet.advance:Click()
Check(sheet:IsShown(), "advance before a request does nothing")
sheet.capture:Click()
mock.RunTimers()
Eq(screenshots, 2, "the diary shortcut and sheet each request one screenshot")
SlashCmdList.ADVENTURERSDIARY("mark photo")
Eq(screenshots, 2, "marking a photo with a sheet open does not photograph the sheet again")
Check(ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)[1].photoMark,
    "the deliberate mark is available while the sheet is open")
for _, event in ipairs({ "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED", "SCREENSHOT_FAILED", "SCREENSHOT_SUCCEEDED" }) do
    mock.fire(event)
    Eq(entry.portraitKey, nil, "an unidentified result cannot confirm the portrait sheet")
    Eq(entry.portraitExportKeys, nil, "an unidentified result cannot advance the sheet")
    Check(sheet:IsShown(), "an unidentified result cannot close the sheet")
end
sheet.capture:Click()
sheet.capture:Click()
mock.RunTimers()
Eq(screenshots, 3, "rapid repeat input during the render deferral makes one request")
sheet.advance:Click()
Check(not sheet:IsShown(), "Done closes the sheet without any result")
Eq(entry.portraitKey, nil, "advancing registers a candidate, not an archive")
local key = entry.portraitExportKeys and entry.portraitExportKeys[1]
Check(type(key) == "string" and #key == 16, "the sheet has a file lookup key")

T.Section("a retry preserves earlier candidates and only the imported content confirms a portrait")
SlashCmdList.ADVENTURERSDIARY("portraits")
sheet.capture:Click()
mock.RunTimers()
sheet.advance:Click()
Eq(entry.portraitExportKeys[1], key, "a frozen portrait reuses its candidate on retry")
Eq(#entry.portraitExportKeys, 1, "repeated frozen exports need only one key")
Eq(entry.portraitKey, nil, "requests alone do not confirm an archive")
local imported = "Interface\\AddOns\\AdventurersDiary\\Portraits\\" .. key .. ".tga"
mock.loadedTextures[imported] = true
header = Open(stranger)
Eq(header.face:GetTexture(), imported, "the archived portrait is preferred to the session snapshot")
Eq(entry.portraitKey, key, "the loaded import confirms the earlier candidate")
Eq(entry.portraitExportKeys, nil, "the confirmed archive clears its candidates")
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
for page = 1, 6 do
    Eq(sheet.advance:GetText(), page <= 5 and ns.L["Next sheet"] or ns.L["Done"], "each sheet has the right advance action")
    sheet.capture:Click()
    mock.RunTimers()
    Eq(screenshots, before + page, "each group of 24 portraits gets a screenshot on request")
    sheet.advance:Click()
end
Check(not sheet:IsShown(), "export stops after the last sheet")
local keys, count = {}, 0
for guid, person in ns.Diary.Each() do
    if guid ~= stranger.guid and person.portraitExportKeys then
        keys[person.portraitExportKeys[1]] = true
        count = count + 1
    end
end
Eq(count, 128, "each person with a snapshot has a candidate file reference")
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

T.Section("the controller can retry a request and advance without a result")
local beforeRetry = screenshots
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
sheet.capture.at, sheet.advance.at, sheet.close.at = { 100, 54, 30 }, { 640, 54, 30 }, { 1180, 54, 30 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
SlashCmdList.ADVENTURERSDIARY("portraits")
local pad = ns.UI.Pad
local scope = pad.Top()
Eq(scope and scope.key, "portraitExport", "the player-opened sheet owns controller navigation")
local catcher = pad.Catcher(sheet)
local function Press(keyName)
    mock.PadPress(catcher, keyName, true)
    mock.PadPress(catcher, keyName, false)
end
Eq(scope.focus:Current().key, "capture", "the first action is to request the screenshot")
Screenshot = function() return false end
Press("PAD1")
mock.RunTimers()
Check(sheet:IsShown(), "an explicitly rejected request leaves the sheet open")
Check(sheet.footer.hint:GetText():find("Try again", 1, true), "rejection offers a retry")
Press("PADDRIGHT")
Eq(scope.focus:Current().key, "close", "advance stays unavailable after a rejected request")
Press("PADDLEFT")
Screenshot = function() error("synthetic screenshot call failure") end
Press("PAD1")
mock.RunTimers()
Check(sheet:IsShown(), "a thrown call also leaves the sheet open")
Screenshot = Capture
Press("PAD1")
mock.RunTimers()
Eq(screenshots, beforeRetry + 1, "the controller retries a screenshot")
Eq(scope.focus:Current().key, "capture", "a request keeps focus on its control")
Press("PADDRIGHT")
Eq(scope.focus:Current().key, "advance", "the player can now advance")
Press("PAD1")
Press("PAD2")
Check(not sheet:IsShown(), "the controller can advance and close")
