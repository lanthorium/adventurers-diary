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
        function texture:IsObjectLoaded() return self:GetTexture() ~= nil end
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
    ns.Diary.Add(player.guid, { quiet = true })
    mock.SetUnit(unit, nil)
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
for i = 1, 32 do
    local other = T.F.Like(friend, { guid = ("Player-4620-1000%04d"):format(i) })
    Add("target", other)
    mock.SetUnit("nameplate1", other)
    mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    mock.SetUnit("nameplate1", nil)
end
Eq(header.face:IsShown(), false, "a recycled snapshot is never shown under someone else's name")
Eq(header.icon:IsShown(), true, "the open page gets the stock portrait on eviction")
