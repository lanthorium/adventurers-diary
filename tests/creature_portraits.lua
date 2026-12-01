local T = ...
local ns, mock = T.Boot(), T.mock
local Section, Check, Eq = T.Section, T.Check, T.Eq
local UI, creatures = ns.UI, ns.UI.Journal.Creatures

local now = mock.now
local function Backdrop(file)
    return "Interface\\AddOns\\" .. ns.addonName .. "\\Art\\Journal\\creature-" .. file .. ".tga"
end
local a = { key = 101, name = "Marsh Drake", displayID = 401, encounters = {
    { kind = "kill", time = now - 60, mapID = 1443, zone = "Desolace" },
} }
local b = { key = 102, name = "Ash Otter", displayID = 402, encounters = {
    { kind = "attempt", time = now - 60, zone = "Winterquell" },
} }
local c = { key = 103, name = "Briar Sentinel", displayID = 403, portrait = 40839, encounters = {} }
local d = { key = 104, name = "Dusky Prowler", displayID = 404, encounters = {
    { kind = "kill", time = now - 120, mapID = 5301 },
    { kind = "loot", time = now - 60 },
} }
mock.mapNames[1452] = "Winterquell"
mock.mapNames[5301], mock.mapTypes[5301], mock.mapParents[5301] = "Siltbank", 5, 1435
mock.mapNames[1435] = "Swamp of Sorrows"
ns.CreatureHistory.List = function() return { a, b, c, d } end
mock.blankDisplays = { [402] = true, [404] = true }
_G.SetPortraitTextureFromCreatureDisplayID = function(texture, id)
    texture.portrait = id
    texture.GetTexture = function() return "RTPortrait" .. id end
end

Section("a generated face is rendered without an opaque portrait texture")
UI.ShowJournal(nil, "creatures")
local page = creatures.Page()
local model = page.portraitModel
local developing = page.portraitDevelopment
Check(developing and developing:IsShown() and developing:GetAlpha() == 1,
    "the selected model begins behind an opaque exposure")
local function Render(elapsed)
    local update = developing:GetScript("OnUpdate")
    if update then update(developing, elapsed) end
end
Check(model and model:IsShown() and model:GetAlpha() == 1,
    "the selected model can draw at full opacity behind the exposure")
Eq(model:GetDisplayInfo(), a.displayID, "the portrait shows the selected creature")
Check(not page.portrait:IsShown() and not model:IsMouseClickEnabled(),
    "the model replaces the flat image and leaves the page controls reachable")
Check(not model.recorded.calls.SetRotation, "the 3D subject stays upright")
Eq(model.model.SetPortraitZoom[1], 1, "the camera uses the dedicated headshot framing")
Check(model.model.SetCamDistanceScale and model.model.SetCamDistanceScale[1] > 1,
    "the headshot leaves clearance around the head")
local photo = page.portraitPhoto
Check(photo and photo:IsShown(), "a ready creature model appears on the field print")
Eq(photo:GetTexture(), Backdrop("badlands"), "Desolace is drawn as dry rocky country")
Check(not photo.recorded.calls.AddMaskTexture, "the field exposure is rectangular")
Check(model:GetWidth() < photo:GetWidth() and model:GetHeight() < photo:GetHeight(),
    "the 3D viewport fits inside the tilted exposure")
local photoPoint, modelPoint = photo.recorded.points[1], model.recorded.points[1]
local function Bend(region)
    local corner = region.recorded.calls.SetVertexOffset
    return corner and corner[2] or 0
end
local function Position()
    local point = page.portraitCard.recorded.points[1].args
    return tostring(point[3]) .. "," .. tostring(point[4])
end
local function Fasteners()
    local shown = {}
    for _, region in ipairs(mock.frames) do
        if page.portraitFasteners and region:GetParent() == page.portraitFasteners and region:IsShown() then
            local kind = region:GetTexture()
            shown[kind] = (shown[kind] or 0) + 1
        end
    end
    return shown
end
local firstBend, firstPosition = Bend(photo), Position()
Check(firstBend ~= 0, "the first field photo is tilted")
Eq(modelPoint.point, photoPoint.point, "the model and exposure are anchored at the same center")
Check(math.abs(modelPoint.args[3] - photoPoint.args[3]) < 0.001
    and math.abs(modelPoint.args[4] - photoPoint.args[4]) < 0.001,
    "the opening and model share their center")
Check(model:GetFrameLevel() < developing:GetFrameLevel()
    and developing:GetFrameLevel() < page.portraitFasteners:GetFrameLevel(),
    "the developing exposure covers the model and leaves the fastenings in front")
Render(0.10)
Render(0.10)
Eq(developing:GetAlpha(), 1, "two frame updates leave the model fully covered")
Render(0.08)
Check(developing:GetAlpha() > 0 and developing:GetAlpha() < 1, "the print develops gradually")
local midway = developing:GetAlpha()
model:GetScript("OnModelLoaded")(model)
Eq(developing:GetAlpha(), midway, "a repeated ready event does not restart the fade")
Render(0.20)
Check(not developing:IsShown() and not developing:GetScript("OnUpdate"),
    "the developed print clears its cover and stops updating")
local brass, tape, pocket = ns.Style.JOURNAL_ART.photoClip, ns.Style.JOURNAL_ART.photoTape, ns.Style.JOURNAL_ART.photoCorner
Check(Fasteners()[brass] == 2, "a brass keeper has a contact shadow")
local stock, keeper
for _, region in ipairs(mock.frames) do
    local texture = region.recorded.calls.SetTexture
    if region:GetParent() == page.portraitCard and region.recorded.sublevel == -2
        and texture and texture[1] == ns.Style.JOURNAL_ART.portraitParchment then
        stock = region
    elseif region:GetParent() == page.portraitFasteners and region.recorded.sublevel == 2
        and texture and texture[1] == brass then
        keeper = region
    end
end
Check(stock and stock:IsShown(), "the field photo has its paper frame")
Check(keeper and math.abs(keeper.recorded.points[1].args[3]) < stock:GetWidth() / 6,
    "the brass keeper sits near the center of the photo's top edge")
ns.SetSetting("flatSheets", true)
Check(not photo:IsShown() and model:IsShown() and stock:IsShown(), "flat paper keeps the portrait on a plain mount")
Eq(Bend(stock), 0, "flat paper straightens the stock")
Eq(model:GetWidth(), photo:GetWidth(), "a square print uses the full viewport")
Eq(Fasteners()[brass], 1, "flat paper keeps the keeper without its shadow")
ns.SetSetting("flatSheets", false)
Check(photo:IsShown(), "restoring paper effects restores the print")
Eq(Bend(photo), firstBend, "restoring paper effects restores the same tilt")

Section("a ready portrait follows the newest encounter with a recorded location")
local function Observe(row)
    row.time = now + #a.encounters
    a.encounters[#a.encounters + 1] = row
    ns.Fire("SD_CREATURE_HISTORY_CHANGED", a.key)
end
Observe({ kind = "kill", mapID = 1429, zone = "Desolace" })
Eq(photo:GetTexture(), Backdrop("woodland"), "the recorded map takes priority over an older place name")
Check(photo:IsShown() and model:IsShown() and model:GetAlpha() == 1,
    "the same visible subject gets its new backdrop without a blank state")
local visit = ns.Instances.New({ name = "Wailing Caverns", instanceID = 43 })
Observe({ kind = "attempt", visitID = visit.id })
Eq(photo:GetTexture(), "Interface\\LFGFrame\\LFGIcon-WailingCaverns", "a recorded dungeon can use its own scenery")
Observe({ kind = "kill", mapID = 900001, zone = "Unmapped Expanse" })
Eq(photo:GetTexture(), ns.Style.JOURNAL_ART.creatureFieldPrint, "a new unsupported place uses the neutral print")
local setTexture = photo.SetTexture
function photo:SetTexture(file)
    if file == Backdrop("grassland") then return false end
    return setTexture(self, file)
end
Observe({ kind = "kill", mapID = 1412 })
Check(photo:IsShown() and photo:GetTexture() == ns.Style.JOURNAL_ART.creatureFieldPrint,
    "a missing habitat texture falls back to the neutral print")
photo.SetTexture = setTexture

Section("a reused portrait separates a late load from the current creature")
creatures.Select(b.key)
Check(Bend(photo) ~= 0 and Bend(photo) * firstBend < 0 and Position() ~= firstPosition,
    "a different creature gets its own position and leans the other way")
Eq(Fasteners()[tape], 1, "another creature is held by a strip of tape")
Eq(model:GetAlpha(), 0, "the previous subject stays hidden during loading")
Check(not photo:IsShown() and developing:IsShown() and developing:GetAlpha() == 1,
    "an unloaded creature shows a blank exposure")
model.display = a.displayID
model:GetScript("OnModelLoaded")(model)
Eq(model:GetAlpha(), 0, "a late event for the previous subject cannot expose that model")
Render(1)
Check(developing:IsShown() and developing:GetAlpha() == 1, "a stale event cannot start developing the print")
model.display = b.displayID
mock.RunTimers()
Check(not model:IsShown() and page.portrait:IsShown() and page.portrait.portrait == b.displayID,
    "an unavailable model falls back to this creature's cached 2D portrait")
Check(not photo:IsShown() and not developing:GetScript("OnUpdate"),
    "the generated 2D image ends the developing phase and uses its own background")
Check(stock:IsShown() and Bend(stock) ~= 0, "the round fallback keeps its tilted paper mount")
local mask = page.portrait:GetMaskTexture(1)
Check(mask and mask:GetParent() == developing, "the native 2D fallback keeps its circular crop on the developing layer")
creatures.Select(a.key)
creatures.Select(b.key)
Check(page.portrait:IsShown() and page.portrait.portrait == b.displayID,
    "a returning creature keeps its cached face while the model is retried")
mock.blankDisplays[402] = nil
model:GetScript("OnModelLoaded")(model)
Check(model:GetAlpha() == 1 and page.portrait:IsShown(), "the cached face covers the model during warm-up")
Render(0.02)
Render(0.02)
Render(0.30)
Check(not page.portrait:IsShown(), "the developed model replaces the cached face")
Eq(photo:GetTexture(), Backdrop("snow"), "a legacy localized zone name can select its backdrop")

Section("file art takes priority over generated portraits")
creatures.Select(a.key)
Eq(Bend(photo), firstBend, "a returning creature keeps its tilt")
Eq(Position(), firstPosition, "a returning creature keeps its position")
Check(model:IsShown() and model:GetAlpha() == 1, "the single model can be reused for an earlier creature")
Render(0.02)
Render(0.02)
Render(0.08)
Check(developing:GetAlpha() < 1, "the reused model can be interrupted mid-fade")
creatures.Select(c.key)
model:GetScript("OnModelLoaded")(model)
Render(1)
Check(not model:IsShown() and page.portrait:IsShown() and not developing:GetScript("OnUpdate"),
    "switching to file art clears any in-progress model fade or late event")
Check(not photo:IsShown(), "file art keeps its own background")
Eq(page.portrait.recorded.calls.SetTexture[1], c.portrait, "recorded art retains its native image")
Check(not page.portrait.recorded.calls.AddMaskTexture, "file art keeps its rectangular corners")
Eq(page.portrait:GetWidth(), photo:GetWidth(), "file art fits the photo opening")
Check(stock:IsShown() and Bend(page.portrait) == Bend(photo), "file art tilts with its paper frame")
Eq(Fasteners()[pocket], 2, "another creature is held by opposite corner pockets")

Section("a delayed model can appear without falling back")
creatures.Select(d.key)
Eq(model:GetAlpha(), 0, "the unloaded model is hidden")
mock.blankDisplays[404] = nil
model:GetScript("OnModelLoaded")(model)
mock.RunTimers()
Check(model:IsShown() and model:GetAlpha() == 1 and not page.portrait:IsShown(),
    "the matching model remains visible after its fallback timer")
Check(photo:IsShown() and developing:IsShown() and developing:GetAlpha() == 1,
    "the fallback timer leaves the newly prepared portrait covered until it can draw")
Eq(photo:GetTexture(), Backdrop("wetland"), "a record without a location retains the most recent recorded submap scene")

Section("flat paper skips the fade after model warm-up")
ns.SetSetting("flatSheets", true)
creatures.Select(b.key)
Render(0.01)
Render(0.01)
Check(developing:IsShown() and developing:GetAlpha() == 1, "flat paper still covers the first two frame updates")
Render(0.01)
Check(not developing:IsShown() and not page.portrait:IsShown(), "flat paper uncovers the ready model in one step")
ns.SetSetting("flatSheets", false)

Section("an unavailable headshot camera uses the generated headshot")
function model:SetPortraitZoom() error("headshot camera unavailable") end
creatures.Select(a.key)
mock.RunTimers()
Check(not model:IsShown() and not photo:IsShown() and page.portrait:IsShown(),
    "a rejected headshot camera falls back to the generated portrait")
Eq(page.portrait.portrait, a.displayID, "the fallback shows the selected creature's headshot")
