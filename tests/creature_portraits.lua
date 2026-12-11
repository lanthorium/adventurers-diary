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
mock.textureDesaturation = true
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
Check(not model.recorded.calls.SetRotation, "the model viewport stays axis-aligned")
Eq(model.model.SetPortraitZoom[1], 1, "the camera uses the dedicated headshot framing")
Check(model.model.SetCamDistanceScale and model.model.SetCamDistanceScale[1] > 1,
    "the headshot leaves clearance around the head")
local photo = page.portraitPhoto
Check(photo and photo:IsShown(), "a ready creature model appears on the field print")
Eq(photo:GetTexture(), Backdrop("badlands"), "Desolace is drawn as dry rocky country")
Check(not photo.recorded.calls.AddMaskTexture, "the field exposure is rectangular")
local function Near(a, b)
    return math.abs(a - b) < 0.000001
end
local function Bend(region)
    local corner = region.recorded.calls.SetVertexOffset
    return corner and corner[2] or 0
end
local function Turn(region)
    local corner = region.recorded.calls.SetVertexOffset
    if not corner then return 0 end
    local x, y = region:GetWidth() / 2, -region:GetHeight() / 2
    return math.atan2(y + corner[3], x + corner[2]) - math.atan2(y, x)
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
local function SharesCenter(region)
    local p, opening = region.recorded.points[1], photo.recorded.points[1]
    return p.point == opening.point and p.args[1] == opening.args[1] and p.args[2] == opening.args[2]
        and Near(p.args[3], opening.args[3]) and Near(p.args[4], opening.args[4])
end
local function FillsExposure(region)
    return SharesCenter(region) and Near(region:GetWidth(), photo:GetWidth())
        and Near(region:GetHeight(), photo:GetHeight())
end
local function SharesExposure(region)
    return FillsExposure(region) and Near(Turn(region), Turn(photo))
end
local function ViewportCoversOpening()
    local angle = Turn(photo)
    local span = photo:GetWidth() * (math.cos(angle) + math.abs(math.sin(angle)))
    return SharesCenter(model) and Bend(model) == 0
        and Near(model:GetWidth(), span) and Near(model:GetHeight(), span)
end
Check(Bend(photo) ~= 0, "the visible window turns with the mounted print")
Check(ViewportCoversOpening(), "the model reaches every edge of the turned exposure without an inner cutoff")
local cover, haze
for _, region in ipairs(mock.frames) do
    if region:GetParent() == developing and region.recorded.calls.SetColorTexture then
        if region.recorded.calls.SetGradient then haze = region else cover = region end
    end
end
Check(cover and SharesExposure(cover), "the developing cover fills the tilted opening")
local function Tone()
    return model.model.SetDesaturation and model.model.SetDesaturation[1]
end
Check(Tone() and Tone() > 0.75, "a ready model begins with its color muted")
Eq(Tone(), photo.recorded.calls.SetDesaturation[1], "the model and scenery use the same tone")
Check(haze and SharesExposure(haze) and haze:IsShown(), "the soft haze stays inside the exposure")
Check(model:GetFrameLevel() < developing:GetFrameLevel()
    and developing:GetFrameLevel() < page.portraitFasteners:GetFrameLevel(),
    "the developing exposure covers the model and leaves the fastenings in front")
Render(0.10)
Render(0.10)
Eq(developing:GetAlpha(), 1, "two frame updates leave the model fully covered")
Render(0.12)
Check(developing:GetAlpha() > 0 and developing:GetAlpha() < 1 and Tone() > 0.75,
    "the image emerges softly before color returns")
local midway = developing:GetAlpha()
model:GetScript("OnModelLoaded")(model)
Eq(developing:GetAlpha(), midway, "a repeated ready event does not restart the fade")
Render(0.25)
Check(developing:GetAlpha() == 0 and Tone() > 0 and Tone() < 0.75,
    "the paper haze clears before the resolving color reaches full strength")
Eq(Tone(), photo.recorded.calls.SetDesaturation[1], "the scene develops with the creature")
Render(0.20)
Check(not developing:IsShown() and not haze:IsShown() and not developing:GetScript("OnUpdate"),
    "the developed print clears its cover and stops updating")
Eq(Tone(), 0, "the finished model returns to full color")
Eq(photo.recorded.calls.SetDesaturation[1], 0, "the finished scenery returns to full color")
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
local firstBend, firstPosition = Bend(stock), Position()
Check(firstBend ~= 0, "the first field print has a tilted paper mount")
local function WindowFollowsStock()
    local tilt = Turn(stock)
    local paper, opening = stock.recorded.points[1].args, photo.recorded.points[1].args
    local dx, dy = opening[3] - paper[3], opening[4] - paper[4]
    local across, up = dx * math.cos(tilt) + dy * math.sin(tilt), -dx * math.sin(tilt) + dy * math.cos(tilt)
    local side, vertical = (stock:GetWidth() - photo:GetWidth()) / 2, (stock:GetHeight() - photo:GetHeight()) / 2
    return Near(Turn(photo), tilt) and Near(across, 0)
        and Near(vertical - up, side) and Near(vertical + up, side + 5)
end
Check(WindowFollowsStock(), "the angled window keeps even top and side borders and a wider bottom border")
local function ForegroundPaper()
    local paper = {}
    for _, region in ipairs(mock.frames) do
        if region:GetParent() == page.portraitFasteners and region:IsShown()
            and region:GetTexture() == stock:GetTexture() then paper[#paper + 1] = region end
    end
    return paper
end
local function PaperCropsViewport()
    local paper = ForegroundPaper()
    if #paper ~= 4 then return false end
    local tilt = Turn(stock)
    local across, along = math.cos(tilt), math.sin(tilt)
    local function Bounds(region)
        local anchor = region.recorded.points[1].args
        local x, y = anchor[3] * across + anchor[4] * along, anchor[3] * along - anchor[4] * across
        local w, h = region:GetWidth() / 2, region:GetHeight() / 2
        return x - w, y - h, x + w, y + h
    end
    for _, edge in ipairs(paper) do
        local x1, y1, x2, y2 = Bounds(edge)
        local uv = edge.recorded.calls.SetTexCoord
        local w, h = stock:GetWidth(), stock:GetHeight()
        if not (edge:GetParent():GetFrameLevel() > model:GetFrameLevel() and Near(Turn(edge), tilt)
            and Near(uv[1], x1 / w + 0.5) and Near(uv[2], x2 / w + 0.5)
            and Near(uv[3], y1 / h + 0.5) and Near(uv[4], y2 / h + 0.5)) then return false end
    end
    local left, top, right, bottom = Bounds(photo)
    local paperLeft, paperTop, paperRight, topEnd = Bounds(paper[1])
    local _, bottomStart, _, paperBottom = Bounds(paper[2])
    local _, _, leftEnd = Bounds(paper[3])
    local rightStart = Bounds(paper[4])
    local extra = model:GetWidth() / 2 * (across + math.abs(along)) - photo:GetWidth() / 2
    return Near(topEnd, top) and Near(bottomStart, bottom) and Near(leftEnd, left) and Near(rightStart, right)
        and paperLeft < left - extra and paperRight > right + extra
        and paperTop < top - extra and paperBottom > bottom + extra
end
Check(PaperCropsViewport(), "foreground paper covers the model beyond the tilted opening")
local function CameraMatchesStock()
    return Near(model:GetCameraRoll(), -Turn(stock))
end
Check(CameraMatchesStock(), "the live subject follows the tilted paper mount through its camera")
Check(keeper and math.abs(keeper.recorded.points[1].args[3]) < stock:GetWidth() / 6,
    "the brass keeper sits near the center of the photo's top edge")
ns.SetSetting("flatSheets", true)
Check(not photo:IsShown() and model:IsShown() and stock:IsShown(), "flat paper keeps the portrait on a plain mount")
Eq(#ForegroundPaper(), 0, "an upright opening needs no foreground crop")
Eq(Bend(stock), 0, "flat paper straightens the stock")
Check(WindowFollowsStock() and SharesExposure(cover), "flat paper straightens the window and its cover")
Check(CameraMatchesStock(), "flat paper also straightens the same live subject")
Eq(model:GetWidth(), photo:GetWidth(), "a square print uses the full viewport")
Eq(Fasteners()[brass], 1, "flat paper keeps the keeper without its shadow")
ns.SetSetting("flatSheets", false)
Check(photo:IsShown(), "restoring paper effects restores the print")
Eq(Bend(stock), firstBend, "restoring paper effects restores the same paper tilt")
Check(CameraMatchesStock(), "restoring paper effects restores the live subject's tilt")
Check(WindowFollowsStock() and ViewportCoversOpening() and SharesExposure(cover) and PaperCropsViewport(),
    "the window, viewport and cover realign after the tilt is restored")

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
local visit = ns.Instances.New({ name = "Stormwind Stockade", instanceID = 34 })
Observe({ kind = "attempt", visitID = visit.id })
Eq(photo:GetTexture(), ns.Style.JOURNAL_ART.creatureHabitats.dungeon, "a stone interior uses the illustrated indoor backdrop")
local raid = ns.Instances.New({ name = "Zul'Gurub", instanceID = 309, instanceType = "raid" })
Observe({ kind = "attempt", visitID = raid.id })
Eq(photo:GetTexture(), ns.Style.JOURNAL_ART.creatureFieldPrint, "an open-air raid keeps the neutral print")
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
Check(Bend(stock) * firstBend < 0 and Position() ~= firstPosition,
    "a different creature gets its own position and leans the other way")
Check(WindowFollowsStock() and ViewportCoversOpening() and SharesExposure(cover),
    "switching tilt directions keeps the whole opening covered while loading")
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
Eq(#ForegroundPaper(), 0, "the flat fallback needs no viewport crop")
Check(stock:IsShown() and Bend(stock) ~= 0, "the round fallback keeps its tilted paper mount")
local mask = page.portrait:GetMaskTexture(1)
Check(mask and mask:GetParent() == developing and FillsExposure(mask) and SharesExposure(page.portrait),
    "the cached portrait and its round crop fit the same opening")
creatures.Select(a.key)
creatures.Select(b.key)
Check(page.portrait:IsShown() and page.portrait.portrait == b.displayID,
    "a returning creature keeps its cached face while the model is retried")
mock.blankDisplays[402] = nil
model:GetScript("OnModelLoaded")(model)
Check(model:GetAlpha() == 1 and page.portrait:IsShown(), "the cached face covers the model during warm-up")
Check(PaperCropsViewport(), "the paper also covers excess model on the opposite tilt")
Check(CameraMatchesStock(), "the reused camera follows the opposite tilt after the new model loads")
Render(0.02)
Render(0.02)
Render(0.40)
Check(developing:GetAlpha() == 0, "the cached face has fully dissolved before the color finishes")
Render(0.20)
Check(not page.portrait:IsShown(), "the developed model replaces the cached face")
Eq(photo:GetTexture(), Backdrop("snow"), "a legacy localized zone name can select its backdrop")

Section("file art takes priority over generated portraits")
creatures.Select(a.key)
Eq(Bend(stock), firstBend, "a returning creature keeps its paper tilt")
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
Eq(Tone(), 0, "interrupting the fade resets the reused model's color")
Eq(photo.recorded.calls.SetDesaturation[1], 0, "interrupting the fade resets the scenery color")
Check(not photo:IsShown(), "file art keeps its own background")
Eq(page.portrait.recorded.calls.SetTexture[1], c.portrait, "recorded art retains its native image")
Check(not page.portrait.recorded.calls.AddMaskTexture, "file art keeps its rectangular corners")
Check(page.portrait:GetWidth() < stock:GetWidth(), "file art fits inside its paper frame")
Check(stock:IsShown() and Bend(page.portrait) * Bend(stock) > 0, "file art tilts with its paper frame")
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
Check(Tone() == 0 and not haze:IsShown(), "flat paper skips the haze and the color treatment")
Render(0.01)
Check(not developing:IsShown() and not page.portrait:IsShown(), "flat paper uncovers the ready model in one step")
ns.SetSetting("flatSheets", false)

Section("a client without working model desaturation still develops the print")
local desaturate = model.SetDesaturation
function model:SetDesaturation() error("desaturation unavailable") end
creatures.Select(d.key)
Render(0.02)
Render(0.02)
Render(0.12)
Check(developing:GetAlpha() > 0 and developing:GetAlpha() < 1 and model:GetAlpha() == 1,
    "the haze still reveals the 3D model when color effects are unsupported")
Render(0.50)
Check(not developing:IsShown() and model:IsShown(), "the fallback effect still finishes")
model.SetDesaturation = desaturate

Section("a client without an adjustable portrait camera can still develop the model")
local roll = model.SetCameraRoll
function model:SetCameraRoll() error("camera roll unavailable") end
creatures.Select(a.key)
Render(0.02)
Render(0.02)
Render(0.60)
Check(model:IsShown() and model:GetAlpha() == 1 and photo:IsShown() and not developing:IsShown(),
    "an unavailable roll keeps the ready live portrait visible")
model.SetCameraRoll = roll

mock.rejectTextureDesaturation = true
creatures.Select(b.key)
Eq(Tone(), 0, "a rejected scenery tone restores the model's color")
Render(0.02)
Render(0.02)
Render(0.60)
Check(not developing:IsShown() and model:IsShown(), "the photo still develops when the scenery rejects a color effect")
mock.rejectTextureDesaturation = nil

Section("an unavailable headshot camera uses the generated headshot")
function model:SetPortraitZoom() error("headshot camera unavailable") end
creatures.Select(a.key)
mock.RunTimers()
Check(not model:IsShown() and not photo:IsShown() and page.portrait:IsShown(),
    "a rejected headshot camera falls back to the generated portrait")
Eq(page.portrait.portrait, a.displayID, "the fallback shows the selected creature's headshot")
