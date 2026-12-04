-- The client's rendered player portraits are session resources. Keep the
-- first clear view by GUID so a reused unit token cannot change the face.
local addonName, ns = ...
local Portraits = {}
ns.PersonPortraits = Portraits

local SIZE, CAPACITY = 64, 128
local LIVE_ATTEMPTS = 2
local ARCHIVE = "Interface\\AddOns\\" .. addonName .. "\\Portraits\\"
local VISIBLE = { visible = true }
local DIRECT = { "target", "focus", "mouseover" }
local EXPORT_TARGETS = { "target", "focus" }
local _, build = GetBuildInfo()
local liveExport = build == "71139"
local portraits, order, nextSlot = {}, {}, 1
local bindings = setmetatable({}, { __mode = "k" })
local live = setmetatable({}, { __mode = "k" })
local camera, source
local archiveProbe, exporting
local available = {}

local function ArchiveKey(key)
    if type(key) == "string" and #key == 16 and key:match("^[0-9a-f]+$") then return key end
end

local function ExportKeys(entry)
    if type(entry.portraitExportKeys) == "table" then return entry.portraitExportKeys end
end

local function DrawArchive(texture, key, verify)
    texture:SetTexture(nil)
    texture:SetTexCoord(0, 1, 0, 1)
    if texture.SetBlockingLoadsRequested then texture:SetBlockingLoadsRequested(true) end
    local accepted = texture:SetTexture(ARCHIVE .. key .. ".tga")
    if texture.SetBlockingLoadsRequested then texture:SetBlockingLoadsRequested(false) end
    local loaded = accepted ~= false and (texture.IsObjectLoaded and ns.Plain(texture:IsObjectLoaded()) == true
        or not texture.IsObjectLoaded and not verify)
    available[key] = loaded or nil
    return loaded
end

local function ShowArchive(texture, entry)
    if not entry then return false end
    local key = ArchiveKey(entry.portraitKey)
    if key and DrawArchive(texture, key) then return true end
    for _, candidate in ipairs(ExportKeys(entry) or {}) do
        if ArchiveKey(candidate) and DrawArchive(texture, candidate, true) then
            if not ns.dbReadOnly then entry.portraitKey, entry.portraitExportKeys = candidate, nil end
            return true
        end
    end
    return false
end

local function HasArchive(entry)
    if not entry or not (entry.portraitKey or entry.portraitExportKeys) then return false end
    if available[ArchiveKey(entry.portraitKey)] then return true end
    archiveProbe = archiveProbe or CreateFrame("Frame"):CreateTexture()
    return ShowArchive(archiveProbe, entry)
end

local function MakeCamera()
    local frame = CreateFrame("OffScreenFrame", nil, UIParent)
    frame:SetSize(SIZE, SIZE)
    frame:SetPoint("TOPLEFT")
    frame:SetMaxSnapshots(CAPACITY)
    local texture = frame:CreateTexture(nil, "ARTWORK")
    texture:SetAllPoints(frame)
    texture:Show()
    frame:Show()
    return frame, texture
end

local function Snapshot(guid)
    local entry = portraits[guid]
    if not entry then return nil end
    local ok, valid = pcall(camera.IsSnapshotValid, camera, entry.id)
    if ok and ns.Plain(valid) == true then return entry.id end
    portraits[guid] = nil
end

local function ModelReady(unit)
    return not IsUnitModelReadyForUI or ns.Plain(IsUnitModelReadyForUI(unit)) == true
end

local function Ready(unit, guid)
    return ns.PlayerGUIDFromUnit(unit, VISIBLE) == guid and ModelReady(unit)
end

local function Draw(texture, unit)
    if type(SetPortraitTexture) ~= "function" then return false end
    texture:SetTexture(nil)
    texture:SetTexCoord(0, 1, 0, 1)
    local ok = pcall(SetPortraitTexture, texture, unit, true)
    return ok and (not texture.IsObjectLoaded or ns.Plain(texture:IsObjectLoaded()) == true)
end

local function Show(texture, id, unit)
    local shown = ShowArchive(texture, ns.Diary.Get(bindings[texture]))
    if not shown and id then
        texture:SetTexCoord(0, 1, 0, 1)
        local ok, applied = pcall(camera.ApplySnapshot, camera, texture, id)
        shown = ok and ns.Plain(applied) == true
    end
    live[texture] = nil
    if not shown and unit then
        shown = Draw(texture, unit)
        if shown then live[texture] = unit end
    end
    if not shown then texture:SetTexture(nil) end
    texture:SetShown(shown == true)
    texture.stock:SetShown(shown ~= true)
    return shown == true
end

local function Refresh(guid, id, unit)
    for texture, who in pairs(bindings) do
        if who == guid then Show(texture, id, unit) end
    end
end

local function Capture(unit, guid)
    -- Forever 71139 can forbid both SetMaxSnapshots and TakeSnapshot even
    -- inside pcall. Skip camera setup and keep the live and imported paths.
    if liveExport or exporting or camera == false then return nil end
    if camera == nil then
        local ok, frame, texture = pcall(MakeCamera)
        camera, source = ok and frame or false, texture
        if not camera then return end
    end
    if not Draw(source, unit) then return end
    local ok, id = pcall(camera.TakeSnapshot, camera)
    id = ok and ns.Plain(id) or nil
    if type(id) ~= "number" then return end

    local old = order[nextSlot]
    if old and portraits[old.guid] == old then
        portraits[old.guid] = nil
        Refresh(old.guid)
    end
    local entry = { guid = guid, id = id }
    portraits[guid], order[nextSlot] = entry, entry
    nextSlot = nextSlot % CAPACITY + 1
    return id
end

function Portraits.Observe(unit, guid)
    if type(SetPortraitTexture) ~= "function" or not guid or Snapshot(guid) or not Ready(unit, guid) then return end
    if HasArchive(ns.Diary.Get(guid)) then return end
    Refresh(guid, Capture(unit, guid), unit)
end

local function FindUnit(guid)
    local found = UnitTokenFromGUID and ns.Plain(UnitTokenFromGUID(guid))
    if type(found) == "string" and Ready(found, guid) then return found end
    local function Match(unit)
        if Ready(unit, guid) then return unit end
    end
    return ns.Units.Each(DIRECT, Match) or ns.Units.Each(ns.Units.Group(), Match)
        or ns.Units.Each(ns.Units.Plates, Match)
end

function Portraits.Bind(texture, guid)
    guid = ns.SafeGUID(guid)
    bindings[texture] = guid
    local id = guid and Snapshot(guid)
    if Show(texture, id) then return end
    local unit = guid and type(SetPortraitTexture) == "function" and FindUnit(guid)
    if unit and not id then id = Capture(unit, guid) end
    Show(texture, id, unit)
end

local function VisibleCompanions()
    local ready, seen = {}, {}
    if type(SetPortraitTexture) ~= "function" then return ready end
    local function Add(unit)
        local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
        local entry = guid and not seen[guid] and ns.Diary.Get(guid)
        if not entry or not ModelReady(unit) or HasArchive(entry) then return end
        seen[guid] = true
        -- Each live attempt needs a new key. An interrupted screenshot
        -- can remain on disk, even though its image was never linked.
        local keys = ExportKeys(entry)
        ready[#ready + 1] = { entry = entry, unit = unit, replaceKey = keys and keys[LIVE_ATTEMPTS] }
    end
    ns.Units.Each(ns.Units.Group(), Add)
    ns.Units.Each(ns.Units.Plates, Add)
    -- Showing a full-screen sheet can clear mouseover.
    ns.Units.Each(EXPORT_TARGETS, Add)
    return ready
end

-- Take a stable list before the exporter displays anything.
function Portraits.Exportable()
    if liveExport then return VisibleCompanions(), true end
    local ready = {}
    for _, entry in ipairs(ns.Diary.List()) do
        local id = Snapshot(entry.guid)
        if id and not HasArchive(entry) then
            local keys = ExportKeys(entry)
            ready[#ready + 1] = { entry = entry, id = id, key = keys and ArchiveKey(keys[1]) }
        end
    end
    return ready
end

function Portraits.SetExporting(on) exporting = on end

function Portraits.ExportValid(item)
    local entry = item.entry
    return not ns.dbReadOnly and ns.Diary.Get(entry.guid) == entry and (not item.unit or Ready(item.unit, entry.guid))
end

function Portraits.RegisterExport(item)
    local entry = item.entry
    local keys = ExportKeys(entry) or {}
    for _, key in ipairs(keys) do if key == item.key then return end end
    if #keys < LIVE_ATTEMPTS then
        keys[#keys + 1] = item.key
    elseif item.replaceKey == keys[LIVE_ATTEMPTS] then
        keys[LIVE_ATTEMPTS] = item.key
    end
    entry.portraitExportKeys = keys
end

function Portraits.ExportImage(texture, item)
    if not Portraits.ExportValid(item) then return false end
    if item.unit then return Draw(texture, item.unit) end
    if Snapshot(item.entry.guid) ~= item.id then return false end
    texture:SetTexCoord(0, 1, 0, 1)
    local ok, applied = pcall(camera.ApplySnapshot, camera, texture, item.id)
    return ok and ns.Plain(applied) == true
end

ns.On("SD_DIARY_ADDED", function(_, guid, unit)
    unit = ns.Plain(unit)
    if type(unit) ~= "string" and type(SetPortraitTexture) == "function" then unit = FindUnit(guid) end
    if unit then Portraits.Observe(unit, guid) end
end)

ns.On("UNIT_PORTRAIT_UPDATE", function(_, unit)
    if not ns.ownGUID or type(SetPortraitTexture) ~= "function" then return end
    unit = ns.Plain(unit)
    if type(unit) ~= "string" then return end
    local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
    if not guid then return end
    if ns.Diary.IsDiary(guid) then
        Portraits.Observe(unit, guid)
    elseif not Snapshot(guid) and Ready(unit, guid) then
        Refresh(guid, nil, unit)
    end
end)

-- A live fallback borrows a unit token. Drop it before the token can name
-- someone else, even if the portrait widget stays open.
local function CheckLive()
    for texture, unit in pairs(live) do
        if ns.PlayerGUIDFromUnit(unit, VISIBLE) ~= bindings[texture] then Show(texture) end
    end
end

for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_MOUSEOVER_UNIT", "GROUP_ROSTER_UPDATE" }) do
    ns.On(event, CheckLive)
end

ns.On("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    unit = ns.Plain(unit)
    for texture, token in pairs(live) do
        if unit == token then Show(texture) end
    end
end)

ns.On("PLAYER_LEAVING_WORLD", function()
    for texture in pairs(live) do Show(texture) end
end)

ns.RegisterStore("person portraits", function(guid)
    if guid then
        portraits[guid] = nil
        for i = 1, CAPACITY do
            if order[i] and order[i].guid == guid then order[i] = nil end
        end
    else
        wipe(portraits)
        wipe(order)
        wipe(available)
        nextSlot = 1
        if camera then pcall(camera.Flush, camera) end
    end
    for texture, who in pairs(bindings) do
        if not guid or who == guid then
            bindings[texture] = nil
            Show(texture)
        end
    end
end)
