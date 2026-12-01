local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local ns = T.Boot()
local Diary, Journey, Pad = ns.UI.YourDiary, ns.Journey, ns.UI.Pad
local mapID, start = 1434, mock.now - 600
mock.mapArt[mapID], mock.mapNames[mapID] = true, "Stranglethorn Vale"
local j = Journey.Begin(ns.ownGUID, start, 12, mapID)
j.segments[1] = { kind = "road", mapID = mapID, from = start + 2, to = start + 90,
    pts = Journey.PackPoints({ 0.36, 0.43, 0.42, 0.52, 0.52, 0.58 }), levelFrom = 12, levelTo = 12 }
j.sittings = ns.Sittings.Lines({ { from = start, to = start + 180 } })
Journey.Touch()

-- Model a map with a registered terrain source. Rendering and exploration
-- coverage are exercised with the actual terrain module in its own checks.
local supported = true
ns.UI.MapArt.OutingTerrainMax = function(id) if supported and id == mapID then return 6 end end
ns.UI.ShowJournal()
local book = ns.UI.JournalFrame()
book.ribbons.map:Click()
local page = ns.UI.JournalMapPage()
local plate = page.plate
Check(plate:IsShown(), "the Map ribbon opens a single-zone outing")

T.Section("the chart zoom extends past the art's native scale")
plate:ZoomAt(20)
Eq(plate.look.goal.f, 2, "the chart zoom reaches twice the native scale")
Eq(ns.Setting("outingTerrain"), false, "terrain detail is off by default")
Check(ns.IsAccountSetting("outingTerrain"), "both maps use an account setting")
Check(page.terrain:IsShown(), "the Map ribbon offers terrain on a supported visit")
Eq(page.terrain:GetText(), "Show terrain detail", "the action shows how to enable it")
Check(page.zone:GetWidth() + page.terrain:GetWidth() < ns.UI.Journal.BOOK.RIGHT_W,
    "the terrain action leaves room for the zone heading")
local chart = plate.look.goal
page.terrain:Click()
Check(ns.Setting("outingTerrain"), "the Map ribbon can turn on terrain")
Eq(page.terrain:GetText(), "Hide terrain detail", "the action shows how to turn it off")
Eq(plate.look.goal.f, chart.f, "enabling terrain keeps chart zoom")
Eq(plate.look.goal.cx, chart.cx, "enabling terrain keeps map position")
plate:ZoomAt(20)
Eq(plate.look.goal.f, 6, "terrain permits a closer zoom")
local previousLook = plate.look
local detailed = previousLook.goal
mock.fire("MAP_EXPLORATION_UPDATED")
Check(plate.look ~= previousLook, "a discovery refresh reevaluates the visible zoomed map")
Eq(plate.look.goal.f, detailed.f, "an exploration refresh preserves terrain zoom")
Eq(plate.look.goal.cx, detailed.cx, "an exploration refresh preserves terrain position")

T.Section("Your Diary shares the preference and the controller can turn it off")
page.read:Click()
local journal = ns.UI.JourneyPage()
if not journal.routeMap then journal.routeLink:Click() end
Check(journal.outingTerrain:IsShown(), "Your Diary offers the same terrain action")
local diaryPlate = journal.plates[1]
diaryPlate:ZoomAt(20)
Eq(diaryPlate.look.goal.f, 6, "Your Diary uses the shared terrain zoom")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local focus, catcher = Pad.Top().focus, Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
-- The mock records anchors without resolving their screen coordinates.
local fit, terrain = journal.outingFit, journal.outingTerrain
local x = terrain.recorded.points[1].args[3]
Check(fit:GetWidth() < x - terrain:GetWidth() / 2, "the footer keeps the terrain and fit actions apart")
fit.at, terrain.at = { fit:GetWidth() / 2, 0 }, { x, 0 }
Check(focus:Focus("fit-outing", "mapFoot"), "the controller reaches the outing actions")
Press("PADDRIGHT")
Eq(focus:Current().key, "terrain", "the controller can move to the terrain action")
Press("PAD1")
Eq(ns.Setting("outingTerrain"), false, "the controller can turn off terrain")
Eq(diaryPlate.look.goal.f, 2, "turning it off clamps to the chart zoom")
Eq(focus:Current().key, "terrain", "the action stays focused after the redraw")
book.ribbons.map:Click()
Eq(page.plate.look.goal.f, 2, "the other map clamps a restored terrain view too")
Press("PADDDOWN")
local mapFocus = Pad.Top().focus
Check(mapFocus:Focus("terrain", "mapHeading"), "the controller reaches the Map ribbon's terrain action")
Press("PAD1")
Eq(ns.Setting("outingTerrain"), true, "the Map ribbon controller can turn on terrain")
Eq(mapFocus:Current().key, "terrain", "the Map ribbon retains terrain focus after changing it")

T.Section("the outing overview keeps terrain handy and visits reachable offscreen")
local away, continent = 1436, 1415
mock.mapArt[away], mock.mapArt[continent], mock.mapNames[away] = true, true, "Westfall"
mock.mapNames[continent], mock.mapTypes[continent] = "Eastern Kingdoms", 2
mock.mapParents[mapID], mock.mapParents[away] = continent, continent
C_Map = setmetatable({ GetMapRectOnMap = function(id, parent)
    if parent == continent then
        if id == mapID then return 0.12, 0.20, 0.12, 0.20 end
        if id == away then return 0.20, 0.28, 0.12, 0.24 end
    end
end }, { __index = C_Map })
j.segments[2] = { kind = "road", mapID = away, from = start + 91, to = start + 166,
    pts = Journey.PackPoints({ 0.36, 0.43, 0.42, 0.52, 0.52, 0.58 }), levelFrom = 12, levelTo = 12 }
Journey.Touch()
ns.Fire("SD_DIARY_CHANGED")
page.fit:Click()
local atlas = page.adventure
Check(atlas and atlas:IsShown(), "the Map ribbon shows the shared outing chart")
Check(page.terrain:IsShown(), "the overview offers the shared terrain toggle")
Eq(page.terrain:GetText(), "Hide terrain detail", "the overview uses the shared terrain setting")
Check(page.zone:GetWidth() + page.terrain:GetWidth() + page.key:GetWidth() < ns.UI.Journal.BOOK.RIGHT_W,
    "both overview actions leave room for the map heading")
local refresh = atlas.RefreshTerrain
function atlas:RefreshTerrain()
    self.terrainRefreshes = (self.terrainRefreshes or 0) + 1
    return refresh(self)
end
local zoom, cx, cy, index = atlas.zoom, atlas.cx, atlas.cy, page.visitIndex
page.terrain:Click()
Eq(ns.Setting("outingTerrain"), false, "the overview mouse action turns terrain off")
Eq(page.terrain:GetText(), "Show terrain detail", "the overview offers terrain again")
Eq(atlas.terrainRefreshes, 1, "the overview refreshes when the terrain setting changes")
Check(atlas:IsShown() and not page.plate:IsShown() and page.visitIndex == index,
    "changing terrain keeps the current overview and visit")
Check(atlas.zoom == zoom and atlas.cx == cx and atlas.cy == cy, "changing terrain keeps the overview view")
Check(mapFocus:Focus("terrain", "mapHeading"), "the controller reaches the Map ribbon overview terrain action")
Press("PAD1")
Eq(ns.Setting("outingTerrain"), true, "the controller turns terrain on directly from the overview")
Eq(mapFocus:Current().key, "terrain", "the controller stays focused after changing overview terrain")
mock.fire("MAP_EXPLORATION_UPDATED")
Eq(atlas.terrainRefreshes, 3, "exploring refreshes the visible overview terrain")
local function WheelAt(view, x, y, delta)
    view.at = { 400, 0, 300 }
    local scale = view:GetEffectiveScale()
    mock.pointer = { (400 + (x - view.cx) * view.zoom * view.aspect) * scale,
        (300 - (y - view.cy) * view.zoom) * scale }
    view.scripts.OnMouseWheel(view, delta)
end
local function WheelIntoZone(view)
    for _ = 1, 18 do WheelAt(view, .16, .16, 1) end
end
WheelIntoZone(atlas)
Check(atlas.zoom > 100 * atlas.fitZoom and atlas:IsShown() and not page.plate:IsShown(),
    "the Map ribbon wheel zooms past terrain scale on the same map")
local terrainZoom = atlas.zoom
WheelAt(atlas, .16, .16, 1)
Check(atlas:IsShown() and atlas.zoom > terrainZoom, "the wheel keeps zooming at close range")
terrainZoom = atlas.zoom
Press("PAD1")
Check(not ns.Setting("outingTerrain") and atlas.zoom == terrainZoom and atlas:IsShown(),
    "turning off overview terrain preserves the close view")
Press("PAD1")
atlas:Fit()
Check(mapFocus:Focus("adventure:1", "adventure"), "the controller can focus an overview pin")
Press("PADDUP")
Eq(mapFocus:Current().group, "mapHeading", "up from the pins reaches the overview actions")
page.terrain.at, page.key.at = { 255, 0 }, { 365, 0 }
Check(mapFocus:Focus("terrain", "mapHeading"), "focus can start at the terrain toggle")
Press("PADDRIGHT")
Eq(mapFocus:Current().key, "map-key", "right from the toggle reaches the map key")
local function PanOff(view)
    view:Zoom(3)
    view:Pan(2 * view.zoom * view.aspect, 2 * view.zoom)
    for _, pin in pairs(view.pins) do Check(not pin:IsShown(), "the visit pin is offscreen") end
end
PanOff(atlas)
Check(mapFocus:Focus(page.visits[index].key, "itinerary"), "the current visit is reachable when the pins are offscreen")
Press("PAD1")
Check(not atlas:IsShown() and page.plate.mapID == mapID, "opening the itinerary row opens the selected visit")
Eq(page.terrain:GetText(), "Hide terrain detail", "the zone offers the shared terrain toggle")
Eq(ns.Setting("outingTerrain"), true, "opening the zone leaves the terrain choice intact")
page.fit:Click()
Check(atlas:IsShown(), "Fit outing still returns to the shared chart")

page.read:Click()
if not journal.routeMap then journal.routeLink:Click() end
journal.outingFit:Click()
Check(journal.adventure and journal.adventure:IsShown(), "Your Diary shows the same outing overview")
local diaryFocus = Pad.Top().focus
Check(diaryFocus:Focus("overview-terrain", "mapFoot"), "the Your Diary terrain action takes focus")
WheelIntoZone(journal.adventure)
Press("PADLTRIGGER")
local beforeTrigger = journal.adventure.zoom
Press("PADRTRIGGER")
Check(journal.adventure.zoom > 100 * journal.adventure.fitZoom and journal.adventure.zoom > beforeTrigger
    and journal.adventure:IsShown(), "the controller keeps zooming the Your Diary overview at close range")
PanOff(journal.adventure)
Eq(journal.outingTerrain:GetText(), "Open zone map", "Your Diary offers the same zone action")
Check(journal.outingOverviewTerrain and journal.outingOverviewTerrain:IsShown(),
    "Your Diary also offers terrain directly on the overview")
local openX = journal.outingTerrain.recorded.points[1].args[3]
local toggleX = journal.outingOverviewTerrain.recorded.points[1].args[3]
Check(openX > journal.outingFit:GetWidth() and toggleX > openX + journal.outingTerrain:GetWidth(),
    "the overview footer leaves space between the map actions")
Check(diaryFocus:Focus("overview-terrain", "mapFoot"), "the controller reaches overview terrain with every pin offscreen")
Press("PAD1")
Eq(ns.Setting("outingTerrain"), false, "Your Diary can turn terrain off while staying in the overview")
Eq(journal.outingOverviewTerrain:GetText(), "Show terrain detail", "Your Diary reflects the new setting")
Check(journal.adventure:IsShown(), "the toggle keeps Your Diary in the overview")
Eq(diaryFocus:Current().key, "overview-terrain", "Your Diary keeps controller focus on the setting")
Press("PAD1")
Eq(ns.Setting("outingTerrain"), true, "Your Diary can enable terrain again")
Check(diaryFocus:Focus("terrain", "mapFoot"), "the controller can reach the zone action with no pins visible")
Press("PAD1")
Check(not journal.adventure:IsShown() and journal.plates[1].mapID == mapID,
    "A opens the selected visit from Your Diary")
Eq(journal.outingTerrain:GetText(), "Hide terrain detail", "the same slot now offers terrain")
Eq(diaryFocus:Current().key, "terrain", "the controller stays at the action after opening the zone")
Press("PAD2")
Check(journal.adventure:IsShown(), "B returns to the outing overview")
supported = false
journal.outingFit:Click()
Check(not journal.outingOverviewTerrain:IsShown() and journal.outingTerrain:IsShown(),
    "an unsupported outing still offers its zone map")

T.Section("the overview can be zoomed anywhere without terrain")
book.ribbons.map:Click()
page.fit:Click()
local selected = page.visitIndex
for _ = 1, 18 do WheelAt(atlas, .24, .16, 1) end
Check(atlas:IsShown() and not page.plate:IsShown() and page.visitIndex == selected and atlas.zoom > 100 * atlas.fitZoom,
    "the wheel zooms into a visited zone without opening it or requiring terrain support")
WheelAt(atlas, .24, .16, -1)
local zoom = atlas.zoom
atlas:Pan((.36 - atlas.cx) * zoom * atlas.aspect, (.16 - atlas.cy) * zoom)
Eq(atlas.zoom, zoom, "panning away from visited zones preserves zoom")
local underCursor = atlas.cx + 40 / (zoom * atlas.aspect)
WheelAt(atlas, underCursor, .16, 1)
Check(atlas:IsShown() and atlas.zoom > zoom, "the wheel keeps zooming over an unvisited spot")
Check(math.abs((underCursor - atlas.cx) * atlas.zoom * atlas.aspect - 40) < .001,
    "the chart point stays under the cursor at close zoom")
local x, y = atlas.cx, atlas.cy
ns.Fire("SD_DIARY_CHANGED")
Check(atlas.zoom > zoom and atlas.cx == x and atlas.cy == y, "refreshing the map preserves the zoom and center")
page.fit:Click()
Check(atlas:IsShown() and atlas.zoom == atlas.fitZoom, "Fit outing restores the full overview after close zoom")
