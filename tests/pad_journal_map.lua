local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local ns = T.Boot()
C_Map = setmetatable({}, { __index = C_Map })
local J, Journey, Pad = ns.UI.Journal, ns.Journey, ns.UI.Pad
local home, away = 1431, 1413
local normalPin, selectedPin = "UI-QuestPoi-QuestNumber", "UI-QuestPoi-QuestNumber-SuperTracked"
local mapIcons = "Interface\\AddOns\\AdventurersDiary\\Art\\Journal\\map-icons.tga"
mock.loadedTextures[mapIcons] = true
C_Texture = { GetAtlasInfo = function(name)
    if name == normalPin or name == selectedPin then return { width = 32, height = 32 } end
end }
mock.mapArt[947] = true
mock.mapArt[home], mock.mapNames[home] = true, "Duskwood"
mock.mapRects[home] = { 0, 0, 5000, 3333 }
GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
C_Map.GetMapArtID = function(id)
    if id == home then return 2152 end
end
local layerTextures = C_Map.GetMapArtLayerTextures
C_Map.GetMapArtLayerTextures = function(id, layer)
    if id == home then
        return { 8061684, 8061688, 8061689, 8061690, 8061691, 8061692,
            8061693, 8061694, 8061695, 8061685, 8061686, 8061687 }
    end
    return layerTextures(id, layer)
end
C_AddOns = setmetatable({}, { __index = C_AddOns })
C_AddOns.GetAddOnMetadata = function(_, key)
    if key == "X-Outing-Art-Revision" then return ns.UI.Cartography.OutingMaterials.revision end
end
for tile = 1, 12 do ns.UI.Cartography.OutingMaterials.files[94700 + tile] = true end
C_Map.GetMapRectOnMap = function(id, parent)
    if parent ~= 947 then return end
    if id == home then return 0.12, 0.29, 0.36, 0.54 end
    if id == away then return 0.65, 0.80, 0.32, 0.54 end
end

Section("the Map ribbon is available with an empty diary")
ns.UI.ShowJournal()
local book = ns.UI.JournalFrame()
Eq(book.ribbons.map.label, "Map", "the ribbon names the new page")
book.ribbons.map:Click()
local page = ns.UI.JournalMapPage()
Eq(J.view, "map", "the ribbon opens its own journal page")
Check(page.empty:IsShown() and not page.read:IsShown() and not page.key:IsShown(),
    "an empty map explains what will appear and hides map controls")
do
    local title = page.title.recorded.points[1].args
    local list = page.list.recorded.points[1].args
    local right = page.right.recorded.points[1].args
    Check(title[1] >= 42 and -title[2] >= 28, "the Map heading crowds the parchment edge")
    Check(list[1] >= 42 and list[1] + page.list:GetWidth() <= 348,
        "the itinerary must leave room for the fore edge and binding")
    Check(-list[2] + page.list:GetHeight() <= 536, "the itinerary reaches the rough foot of the page")
    Check(right[1] >= 404 and right[1] + page.right:GetWidth() <= 852,
        "the map and its actions must stay inside the right leaf")
end

local newest = mock.now - 120
local start = newest - ns.DAY
local old = start - ns.DAY
local j = Journey.Begin(ns.ownGUID, old, 12, home)
local function Road(mapID, from, to, points)
    local road = { kind = "road", mapID = mapID, from = from, to = to, pts = Journey.PackPoints(points),
        levelFrom = 12, levelTo = 12 }
    j.segments[#j.segments + 1] = road
    return road
end
local earlier = Road(home, old, old + 60, { 0.16, 0.52, 0.19, 0.53, 0.21, 0.56 })
local departure = Road(home, start, start + 30, { 0.21, 0.55, 0.42, 0.54, 0.61, 0.58 })
local inRavenHill = Road(home, start + 31, start + 40, { 0.185, 0.43, 0.198, 0.47, 0.215, 0.49 })
local between = Road(away, start + 50, start + 75, { 0.30, 0.40, 0.44, 0.43, 0.68, 0.48 })
local returned = Road(home, start + 95, start + 123, { 0.72, 0.62, 0.74, 0.68, 0.78, 0.71 })
Journey.Level(j, 13, newest, { mapID = home })
j.sittings = ns.Sittings.Lines({
    { from = old, to = old + 90 },
    { from = start, to = start + 90 },
    { from = start + 94, to = start + 135 },
    { from = newest, to = newest + 60 },
})
local story = "Waited by the ridge until the patrol passed."
local note = ns.Custom.Insert("travelnote", { description = story },
    { mapID = away, x = 0.66, y = 0.48, from = between.from, to = between.to })
Journey.Touch()
ns.Fire("SD_DIARY_CHANGED")

local function Row(wanted)
    for i, item in ipairs(page.list.data) do
        if wanted(item) then
            page.list:Reveal(i)
            return page.list:RowOf(i)
        end
    end
end

Section("the latest mapped day opens as a chronological journey")
Eq(page.dateIndex, 2, "a newer day without coordinates does not open before a mapped day")
Eq(#page.visits, 3, "the day follows the archive's out-and-back itinerary")
local atlas = page.adventure
Check(atlas:IsShown() and atlas.geography.mapID == 947 and atlas.pins[2]:IsShown(),
    "the cross-continent day opens on one chart")
Eq(atlas.last, 3, "the dated chart includes the later sitting")
Eq(page.zone:GetText(), ns.UI.Format.DayLabel(page.day, page.now), "the overview heading names the selected day")
Eq(page.earlier:GetText(), "Previous day", "the navigation describes the date change")
Eq(page.later:GetText(), "Next day", "the navigation describes the date change")
local times = { start, between.from, returned.from }
local drawn = {}
for i, at in ipairs(times) do
    local clock = ns.UI.Format.Clock(at)
    local pin = atlas.pins[i]
    Check(pin:IsShown() and pin.time:IsShown(), "each visible visit prints its time on the map")
    Eq(pin.time:GetText(), clock, "the pin uses the recorded arrival time")
    Eq(pin.number:GetText(), tostring(i), "the numbered stops follow the full day's order")
    local anchor = pin.recorded.points[1].args
    local x, y = anchor[3], -anchor[4]
    local right, bottom = x + pin:GetWidth(), y + pin:GetHeight()
    Check(x >= 0 and y >= 0 and right <= atlas:GetWidth() and bottom <= atlas:GetHeight(),
        "timestamps stay within the chart frame")
    for _, prior in ipairs(drawn) do
        Check(right <= prior[1] or x >= prior[3] or bottom <= prior[2] or y >= prior[4],
            "time labels from nearby visits have separate hit areas")
    end
    drawn[i] = { x, y, right, bottom }
    Check(Row(function(item) return item.key == page.visits[i].key end).item.text:find(clock, 1, true) == 1,
        "the itinerary starts each visit with the same timestamp")
end
local atlasAt = atlas.recorded.points[1].args
Check(atlasAt[1] == page.right and atlasAt[3] >= 0
    and atlasAt[3] + atlas:GetWidth() <= page.right:GetWidth(), "the chart must fit within the right leaf")
local function KeyContains(phrase)
    for _, line in ipairs(GameTooltip.lines or {}) do
        if line[1]:find(phrase, 1, true) then return true end
    end
    return false
end
Check(page.key:IsShown() and page.key:GetText() == "Map key", "the map has a compact key in its heading")
page.key:Click()
Check(GameTooltip.shown and KeyContains("Numbered pins") and KeyContains("direction"),
    "opening the key explains the pins and arrowheads")
Check(KeyContains("visit list"), "the key points to the other way of opening a zone")
Check(KeyContains("Scroll to zoom"), "the key explains the mouse controls")
Check(not page.hint:IsShown(), "the normal map leaves the footer to its actions")
local mapBottom = -atlas.recorded.points[1].args[4] + atlas:GetHeight()
local actionsTop = -page.fit.recorded.points[1].args[2]
Check(actionsTop - mapBottom > 0 and actionsTop - mapBottom <= 16,
    "the map extends down to the action row with a small gap")
Check(-page.right.recorded.points[1].args[2] + actionsTop + page.fit:GetHeight() <= 536,
    "the actions stay inside the parchment")
ns.Cartography.Store.SetPreferred("finish")
Check(atlas.cartography and atlas.cartography.active > 0,
    "the Map ribbon applies Finished Map to the outing overview")
page.key:Click()
Check(KeyContains("Finished Map"), "the key reflects the current shading style")
page.key.scripts.OnLeave(page.key)
page.date:Click()
page.key:Click()
Check(KeyContains("Numbered pins") and not KeyContains("visit list"),
    "date browsing keeps the pin help without referring to the hidden visit list")
page.key.scripts.OnLeave(page.key)
page.date:Click()
ns.Cartography.Store.SetPreferred("auto")
local activeArt, quietArt = atlas.pins[1].fill.recorded.calls, atlas.pins[2].fill.recorded.calls
Eq(activeArt.SetTexture[1], mapIcons, "the selected stop uses the original gold medallion")
Eq(activeArt.SetTexCoord[1], 0.25, "the selected stop uses the second cell")
Eq(quietArt.SetTexture[1], mapIcons, "other stops use the original bronze medallion")
Eq(quietArt.SetTexCoord[1], 0, "the normal stop uses the first cell")
Check(not page.world:IsShown(), "the world action is hidden without OpenMap")
local Bridge = ns.UI.OpenMap
local available, show = Bridge.Available, Bridge.Show
Bridge.Available = function() return true end
Bridge.Show = function(visits, first, last)
    Eq(first, 1, "the world map starts with the day's first visit")
    Eq(visits[last].from, returned.from, "the world map includes the later sitting from the day")
    return true
end
ns.Fire("SD_DIARY_CHANGED")
Check(page.world:IsShown(), "the world action is available when OpenMap is ready")
page.world:Click()
Bridge.Available, Bridge.Show = available, show
atlas.scripts.OnMouseWheel(atlas, 2)
Check(atlas.zoom > atlas.fitZoom, "the mouse wheel zooms the whole outing")
local oldX = atlas.cx
mock.pointer = { 200, 200 }
atlas.scripts.OnMouseDown(atlas, "LeftButton")
mock.pointer = { 236, 200 }
atlas.scripts.OnUpdate(atlas)
atlas.scripts.OnMouseUp(atlas, "LeftButton")
Check(atlas.cx < oldX and not atlas.scripts.OnUpdate, "dragging moves the map and releasing stops the drag")
page.fit:Click()
Eq(page.fit:GetText(), "Fit day", "the map action describes the whole day's scope")
Eq(atlas.zoom, atlas.fitZoom, "Fit day brings the full route back into view")
atlas.pins[1]:Click()
Eq(page.plate.mapID, home, "the day begins on the departure map")
page.key:Click()
Check(not KeyContains("Numbered pins"), "the visit key describes only its own marks")
page.key.scripts.OnLeave(page.key)
Eq(page.plate.data.roads[1], departure, "the opening map draws the first outing's own road")
Eq(page.plate.data.roads[2], inRavenHill, "the visit includes its additional Raven Hill stretch")
Eq(#page.plate.data.roads, 2, "the return road is not joined to the departure")
for _, style in ipairs(ns.Cartography.STYLES) do
    ns.Cartography.Store.SetPreferred(style)
    local painted
    local paint = page.plate.cartography
    for _, pool in ipairs({ paint.base, paint.over }) do
        for _, tile in ipairs(pool) do
            if tile:IsShown() and type(tile.cartographyPath) == "string"
                and tile.cartographyPath:match("8061%d+_" .. style .. "%d%.tga$") then
                painted = true
                break
            end
        end
    end
    Check(painted, "Duskwood uses the registered client tile's prepared " .. style .. " material")
end
ns.Cartography.Store.SetPreferred("auto")
local second = page.visits[2]
page.fit:Click()
atlas.pins[2]:Click()
Eq(page.plate.data.roads[1], between, "choosing a stop opens that exact visit")
mock.loadedTextures[mapIcons] = nil
page.fit:Click()
Eq(atlas.pins[1].fill.recorded.calls.SetAtlas[1], normalPin, "a previously selected marker returns to its quiet art")
Eq(atlas.pins[2].fill.recorded.calls.SetAtlas[1], selectedPin, "selection moves to the matching marker")
atlas.pins[2]:Click()
Row(function(item) return item.key == second.key end):Click()
Eq(page.plate.mapID, away, "the middle visit turns to a second zone")
Eq(page.plate.data.roads[1], between, "the middle map uses only that recorded road")

Section("the itinerary, map marks and text share the same evidence")
local noteLabel = ns.Fmt(ns.L["%1$s, %2$s"], ns.UI.Format.Clock(note.t), story)
local item = Row(function(row) return row.text == noteLabel end)
Check(item, "the road note and its time are together in the day's itinerary")
local mark
for _, m in ipairs(page.plate:Marks()) do
    if m.what == "travelnote" then mark = m.frame end
end
Check(mark and mark.action, "the existing note mark can select the matching story row")
mark.scripts.OnMouseUp(mark, "LeftButton")
Check(page.moment and (page.moment.travelnote.customOf or page.moment.travelnote) == note,
    "clicking the mark selects the recorded note")
Check(Row(function(row) return row.text == noteLabel end).item.current, "the story row indicates the selection")
Check(page.plate:InView(page.moment.x, page.moment.y), "the selected moment is in view")
page.plate:ZoomAt(-1)
local zoom = page.plate.look.goal.f
page.plate.scripts.OnHide(page.plate)
book.ribbons.people:Click()
book.ribbons.map:Click()
Eq(page.visitIndex, 2, "returning to the ribbon preserves the visit")
Eq(page.plate.look.goal.f, zoom, "returning preserves the map zoom")
Journey.Touch()
ns.Fire("SD_DIARY_CHANGED")
Check(page.moment and (page.moment.travelnote.customOf or page.moment.travelnote) == note,
    "a changed recap preserves a moment by its recorded source")

page.read:Click()
Eq(J.view, "journey", "the text link opens Your Diary")
local diary, journeyPage = ns.UI.YourDiary, ns.UI.JourneyPage()
local dated, outing = diary.OutingAt(note.t)
Eq(journeyPage.open, dated.index, "the link opens the correct diary date")
Eq(journeyPage.piece, outing, "the link opens the correct outing on that date")
book.ribbons.map:Click()
Eq(page.visitIndex, 2, "the text link leaves the map selection in place")

Section("date browsing lets the reader jump without changing the active visit until selection")
local day = page.day
page.date:Click()
Check(page.browsing and page.day == day, "browsing dates keeps the selected map")
for _, m in ipairs(page.plate:Marks()) do
    if m.what == "travelnote" then
        m.frame.scripts.OnMouseUp(m.frame, "LeftButton")
        break
    end
end
Check(not page.browsing and page.moment and page.moment.travelnote,
    "clicking the visible map from the date index returns to the selected story")
page.date:Click()
page.date:Click()
Check(not page.browsing and page.visitIndex == 2, "leaving the date index keeps the itinerary")
page.date:Click()
Row(function(row) return row.key == "day:" .. day end):Click()
Check(not page.browsing and page.visitIndex == 2 and page.moment, "choosing the current day keeps the selected place")
page.earlier:Click()
Eq(page.plate.data.roads[1], earlier, "the previous date shows its own route")
Check(page.zone:GetText():find(ns.UI.Format.Clock(earlier.from), 1, true), "a single visit shows its recorded time")
page.later:Click()
Check(atlas:IsShown() and atlas.first == 1 and atlas.last == 3, "the next date shows all of its visits")
page.later:Click()
Check(page.empty:IsShown() and not page.plate:IsShown(), "a date without coordinates has an honest empty map")
page.date:Click()
Row(function(row) return row.key == "day:" .. day end):Click()
Eq(page.day, day, "choosing a date returns to its itinerary")
Row(function(item) return item.key == page.visits[3].key end):Click()
Eq(page.plate.data.roads[1], returned, "the return visit draws the second outing's road")
Check(not atlas:IsShown(), "the single-zone outing has the whole page for its local map")

Section("the controller reaches the dates, visits, map and diary link")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Press("PADLSHOULDER")
Eq(J.view, "journey", "left shoulder returns to Your Diary")
Press("PADRSHOULDER")
Eq(J.view, "map", "right shoulder opens Map")
local focus = Pad.Top().focus
Eq(focus:Current().key, "title:map", "the page title holds focus on a ribbon turn")
Press("PADDDOWN")
Check(focus:Focus("date", "nav"), "the reader can focus the date")
Press("PAD1")
Eq(focus:Current().key, "day:" .. day, "the date browser focuses the current day")
Press("PAD2")
Eq(focus:Current().key, "date", "back closes the dates and restores the date link")
Check(focus:Focus(page.visits[2].key, "itinerary"), "the second map is reachable")
Press("PAD1")
Eq(page.plate.mapID, away, "selecting a visit has the same result as mouse")
Press("PAD2")
Check(focus:Focus("adventure:1", "adventure"), "a controller can choose the first stop on the outing map")
Press("PADDUP")
if focus:Current().group == "adventure" then Press("PADDUP") end
Eq(focus:Current().group, "mapHeading", "up from the pins reaches the map heading")
Check(focus:Focus("map-key", "mapHeading"), "the map key is reachable with a controller")
Press("PAD1")
Check(GameTooltip.shown and KeyContains("Numbered pins") and not KeyContains("Scroll to zoom"),
    "the gamepad opens the key with map help suited to its input")
Press("PADDDOWN")
Check(not (GameTooltip.shown and GameTooltip.text == "Map key"), "leaving the map key closes its tooltip")
Check(focus:Focus("adventure:1", "adventure"), "the first stop remains reachable from the heading")
Press("PAD1")
Eq(page.plate.data.roads[1], departure, "pressing the stop opens its recorded stretch")
focus:Focus(page.visits[2].key, "itinerary")
Press("PAD1")
Press("PADDRIGHT")
Eq(focus:Current().group, "marks", "the reader can move from the itinerary to the map")
Check(catcher:IsGamePadStickEnabled(), "the map takes the pan stick")
local before = page.plate.look.goal.f
Press("PADLTRIGGER")
Check(page.plate.look.goal.f < before, "the controller can zoom out")
page.plate:ZoomAt(10)
page.plate:PanTo(0.87, 0.5)
Pad.Refresh()
for _, focused in ipairs(focus.groups.marks.items) do
    local mx, my = page.plate:MapAtCard(unpack(focused.frame.padAt))
    Check(mx and page.plate:InView(mx, my), "a controller mark is visible inside the cropped map")
end
Check(focus:Focus("read", "actions"), "the diary link is reachable")
Press("PAD1")
Eq(J.view, "journey", "the controller opens the written outing")

Section("a city visit stays selectable when its map extends beyond the outdoor chart")
local glades, city, continent = 1420, 1458, 1415
GetBuildInfo = function() return "1.60.1", "71139" end
C_Map.GetMapArtID = function(id) return id == glades and 2126 or nil end
C_Map.IsCityMap = function() return false end
local mapRect = C_Map.GetMapRectOnMap
local left, right, _, bottom = ns.UI.MapArt.TerrainRect(glades, continent)
C_Map.GetMapRectOnMap = function(id, parent)
    if id == city and parent == continent then
        return left + 0.03, right - 0.05, bottom - 0.025, bottom + 0.025
    end
    return mapRect(id, parent)
end
ns.db.settings.revealMap = true
mock.mapTypes[continent] = 2
mock.mapNames[glades], mock.mapNames[city], mock.mapNames[continent] = "Tirisfal Glades", "Undercity", "Eastern Kingdoms"
mock.mapParents[glades], mock.mapParents[city] = continent, continent
mock.mapArt[glades], mock.mapArt[city], mock.mapArt[continent] = true, true, true
Road(glades, newest + 4, newest + 18, { 0.60, 0.60, 0.61, 0.61 })
Road(city, newest + 21, newest + 30, { 0.50, 0.47, 0.51, 0.50 })
Road(glades, newest + 33, newest + 42, { 0.58, 0.64, 0.60, 0.65 })
Road(city, newest + 44, newest + 51, { 0.58, 0.57, 0.59, 0.60 })
Journey.Touch()
book.ribbons.map:Click()
page.later:Click()
local chart = page.adventure
Check(chart:IsShown() and chart.geography and chart.geography.mapID == continent,
    "the surface approach and the city still share geographic context")
Check(chart.pins[4]:IsShown(), "the fourth visit is visible on the same outing map")
local file = chart.tiles[1].mapArtFile
Check(file >= continent * 100 + 1 and file <= continent * 100 + 12,
    "the common chart draws native map tiles instead of surface terrain over a city interior")
local outdoorArt, cityArt = false, false
for _, surface in ipairs(chart.details) do
    if surface:IsShown() then
        for _, tile in ipairs(surface.tiles) do
            if tile:IsShown() then
                local id = math.floor(tile.mapArtFile / 100)
                outdoorArt, cityArt = outdoorArt or id == glades or surface.washes.used > 0, cityArt or id == city
            end
        end
    end
end
Check(outdoorArt, "the outing still paints outdoor detail beside the city visit")
Check(not cityArt, "the atlas never paints an inset across the edge of the outdoor chart")
chart.pins[2]:Click()
Eq(page.plate.mapID, city, "the city caption opens the local city floor")
mock.mapParents[city] = nil
page.fit:Click()
Check(not chart:IsShown() and page.plate.mapID == city, "unregistered visits keep their own maps")
Eq(page.fit:GetText(), "Fit visit", "the fallback action describes the visible scope")
Check(page.hint:IsShown() and page.hint:GetText() == "These visits have no shared map.",
    "the fallback visibly explains the missing overview")
Row(function(item) return item.key == page.visits[3].key end):Click()
Check(page.hint:IsShown() and page.fit:GetText() == "Fit visit", "the separate-map status follows the selected visit")
