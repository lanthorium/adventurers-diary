local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local ns = T.Boot()
local C, U = ns.Cartography, ns.UI.Cartography
local pack = C.Packs.ordered[1]

Section("prepared styles share fixed geography and preserve the sighting total")
local cells = { [16 * 50 + 32] = 40, [0] = 9 }
local snapshot = C.FromCells(cells, ns.Heat.GRID, pack.width, pack.height)
local engine = C.Engine.New()
local ivory = engine:Build(pack, snapshot, "ivory")
local finish = engine:Build(pack, snapshot, "finish")
Eq(ivory.base, "original", "ivory begins with original art")
Eq(finish.base, "draft", "finished map begins with the subdued plate")
Eq(engine.builds, 1, "the two styles reuse the same field")
Eq(#ivory.commands, #finish.commands, "a style change preserves field geometry")
Check(#ivory.commands > 0, "fixture paints the field")
for i, shape in ipairs(ivory.commands) do
    local other = finish.commands[i]
    Check(shape.x == other.x and shape.y == other.y and shape.w == other.w and shape.h == other.h
        and shape.level == other.level, "each classified area has identical geometry")
end
Eq(ivory.total, 49, "the count includes cells past precinct coverage")
Eq(C.Band(0.7, C.FIELD_THRESHOLDS), 1, "the first field threshold is inclusive")
Eq(C.Band(4, C.FIELD_THRESHOLDS), 2, "the second field threshold is inclusive")
Eq(C.Band(16, C.FIELD_THRESHOLDS), 3, "the third field threshold is inclusive")
local blocks = engine:Build(pack, snapshot, "blocks")
Eq(blocks.total, 49, "the block style keeps the same total")
Eq(blocks.assigned + blocks.unassigned, blocks.total, "no observations disappear")
Check(blocks.unassigned >= 9, "sightings outside the authored coverage remain unassigned")

Section("a partial overlap in a second precinct is ambiguous")
local large = { x = 0, y = 0, w = 50, h = 50, poly = { {0, 0}, {50, 0}, {50, 50}, {0, 50} } }
local overlap = { x = 5, y = 4, w = 7, h = 7, poly = { {5, 4}, {12, 4}, {12, 11}, {5, 11} } }
local coarse = C.FromCells({ [0] = 32, [1] = 8, [2] = 7 }, 5, 50, 50)
local summary = C.SummarizePrecincts(coarse, { large, overlap })
Eq(summary.counts[1], 7, "the cell contained in only one precinct is assigned")
Eq(summary.counts[2], 0, "no cell wholly fits the small precinct")
Eq(summary.unassigned, 40, "both cells crossing a second boundary are unassigned")
for i, count in ipairs({ 1, 8, 32 }) do
    Eq(C.Band(count, C.PRECINCT_THRESHOLDS), i, "each precinct threshold is inclusive")
end

Section("all 50 × 50 sighting cells survive the drawing budget")
local full = {}
for cell = 0, 2499 do full[cell] = cell % 11 + 1 end
local whole = C.FromCells(full, 50, pack.width, pack.height)
Eq(#whole.points, 2500, "every occupied cell is retained")
local kit = { Split = function(x0, y0, x1, y1, emit) emit(x0, y0, x1, y1, 1) end }
local box = { x = 30, y = 58, w = 540, h = 360, crop = 0.022 }
local plan, printed = U.Paint.Prepare(engine, pack, whole, "finish", kit, box)
Check(plan and #printed <= C.MAX_REGIONS, "the complete folded-plan budget allows a rendered plate")
Eq(plan.total, whole.total, "the drawing budget never drops sightings")
Eq(#plan.commands <= C.MAX_COMMANDS, true, "the overlay plan also fits its budget")
Eq(printed[1].u0, box.crop * pack.width / 1024, "prepared base respects the native horizontal crop")

Section("all three styles paint over the artwork available on the map")
local nativeBox = { x = 30, y = 58, w = 540, h = 360 }
local function Centre(row, column)
    return nativeBox.x + (column + .5) / 50 * nativeBox.w, nativeBox.y + (row + .5) / 50 * nativeBox.h
end
local function WashAt(regions, x, y)
    for _, region in ipairs(regions) do
        if x >= region.x0 and x < region.x1 and y >= region.y0 and y < region.y1 then
            return region.ink[4]
        end
    end
end
local pattern = { [0] = 1, [10 * 50 + 10] = 8, [25 * 50 + 25] = 32 }
local nativeIvory, ivoryColors = U.Paint.PrepareNative(engine, pattern, "ivory", kit, nativeBox, 50)
local nativeFinish, finishColors = U.Paint.PrepareNative(engine, pattern, "finish", kit, nativeBox, 50)
local nativeBlocks, blockColors = U.Paint.PrepareNative(engine, pattern, "blocks", kit, nativeBox, 50)
Eq(nativeIvory.commands, nativeFinish.commands, "Ivory and Finished Map sample the same field and bands")
Eq(nativeIvory.total, 41, "Ivory keeps all recorded counts")
Eq(nativeFinish.total, 41, "Finished Map keeps all recorded counts")
Eq(nativeBlocks.total, 41, "Painted Blocks keeps all recorded counts")
Check(WashAt(ivoryColors, Centre(0, 0)) < WashAt(ivoryColors, Centre(25, 25)),
    "higher sighting signal leaves a paler impression")
Eq(WashAt(ivoryColors, Centre(48, 48)), nil, "Ivory leaves places outside the field in their original colours")
Check(WashAt(finishColors, Centre(48, 48)) > WashAt(finishColors, Centre(0, 0)),
    "the finished map subdues open paper and brings back colour with nearby sightings")
Eq(WashAt(finishColors, Centre(25, 25)), nil, "the strongest band displays the full underlying colours")
local ivoryPeak = WashAt(ivoryColors, Centre(25, 25))
local finishedGround = WashAt(finishColors, Centre(48, 48))
Check(ivoryPeak <= .40 and finishedGround <= .40,
    "native field styles leave most of the contrast in the underlying map")
local a, b, c = WashAt(blockColors, Centre(0, 0)), WashAt(blockColors, Centre(10, 10)), WashAt(blockColors, Centre(25, 25))
Check(a and b and c and a < b and b < c, "Painted Blocks uses fixed 1, 8 and 32 count bands")
Eq(WashAt(blockColors, Centre(10, 11)), nil, "a painted cell does not spread into its neighbour")
Eq(#nativeBlocks.commands, 3, "a corner sighting and both isolated cells paint their own blocks")

Section("the real People sheet uses Cartography without the pack and approval requires both maps and position")
local mapID = 9001
mock.mapID, mock.mapNames[mapID], mock.mapArt[mapID] = mapID, "Stormwind City", true
mock.position = { x = 0.48, y = 0.54 }
local artID = 45001
C_Map = setmetatable({}, { __index = C_Map })
C_AddOns = setmetatable({}, { __index = C_AddOns })
C_Map.GetMapArtID = function() return artID end
local installedRevision
local metadata = C_AddOns.GetAddOnMetadata
C_AddOns.GetAddOnMetadata = function(name, key)
    if name == ns.addonName and key == "X-Cartography-Revision" then return installedRevision end
    return metadata(name, key)
end

local guid = "Player-0000-0000FACA"
ns.Characters.Observe(guid, { first = "Testwalker" })
ns.Diary.Add(guid, { source = "test" })
local record = ns.Characters.Get(guid)
record.heat = { [mapID] = cells, [1412] = { [1050] = 1 } }
ns.UI.ShowJournal()
ns.UI.SetJournalView("people")
ns.UI.SelectPerson(guid)
local profile = ns.UI.Journal.journal.profile
profile.tabMap:Click()
local view = profile.map
local function NativeStyle(expected)
    local art = view.cartography
    Check(art.plan and art.plan.native and art.paint.active > 0, "the sheet paints on client map art")
    Eq(art.style, expected, "the sheet shows the expected style")
end
Check(view:IsShown() and view.cellCount > 0, "the People sheet draws without prepared artwork")
NativeStyle("ivory")
Eq(view.legend:GetText(), "49 sightings here", "the key names the metric and gives the complete count")
U.Review.Open()
Eq(U.Review.view, nil, "missing artwork does not open an empty review")

Section("Cartography settings show selectable map previews without the artwork pack")
mock.mapArt[1453] = true
ns.UI.ShowSettings("cartography")
local pane = ns.UI.SettingsPage().panes.cartography
local options = {}
for _, button in ipairs({ pane:GetChildren() }) do
    if button.frameType == "Button" then options[button:GetText()] = button end
end
local art, baseTiles = {}, {}
local ivoryRight, blocksLeft = -math.huge, math.huge
for _, region in ipairs(mock.frames) do
    if region.frameType == "Texture" and region:IsShown() then
        local button = region:GetParent()
        art[button] = (art[button] or 0) + 1
        local texture = region:GetTexture()
        if type(texture) == "number" and texture >= 145301 and texture <= 145312 then
            baseTiles[button] = (baseTiles[button] or 0) + 1
        elseif button == options.Automatic and region.recorded.sublevel == -1 then
            local colour = region.recorded.calls.SetColorTexture
            local x = region.recorded.points[1].args[1]
            if colour[1] > 2 * colour[2] then
                blocksLeft = math.min(blocksLeft, x)
            else
                ivoryRight = math.max(ivoryRight, x + region:GetWidth())
            end
        end
    end
end
for _, id in ipairs({ "auto", "ivory", "blocks", "finish" }) do
    local name = U.StyleName(id)
    local button = options[name]
    Check(button and button:IsShown(), name .. " is a visible button on the settings page")
    if button then
        Check(button:GetHeight() >= 60 and (art[button] or 0) > 4, name .. " has a map thumbnail in its click target")
        local mapTiles = baseTiles[button] or 0
        Check(mapTiles > 0 and mapTiles < 12, name .. " shows a close-up of the client map")
        button:Click()
        Eq(C.Store.Preferred(), id, "clicking " .. name .. " immediately saves it")
        Eq(button.current, true, "the choice is marked as current")
        Check(button.selectionMark:IsShown(), "the current choice has a visible tick")
        Eq(ns.UI.SettingsPage():Section(), "cartography", "choosing a style stays in Cartography")
        Eq(U.Review.view, nil, "choosing a style does not create a review sheet")
    end
end
Check(ivoryRight > 0 and blocksLeft < math.huge and ivoryRight <= blocksLeft + 0.001,
    "Automatic shows ivory on the left and painted blocks on the right")
if options.Automatic and options["Finished Map"] then
    C.Store.SetPreferred("auto")
    Eq(options.Automatic.current, true, "external changes update the selected preview")
    Eq(options["Finished Map"].current, false, "only the current style stays marked")
end
ns.UI.SetJournalView("people")
if not view:IsShown() then profile.tabMap:Click() end

installedRevision = "different-artwork"
Check(not U.Client.HasArtwork(), "a different artwork revision cannot be used")
installedRevision = pack.revision
for _, asset in pairs(pack.assets) do
    Check(asset.path:find("Interface\\AddOns\\" .. ns.addonName .. "\\Art\\Cartography\\", 1, true) == 1,
        "prepared textures are inside the main add-on")
end
ns.SetSetting("revealMap", true)
Eq(next(C.Store.Get().bindings), nil, "no map is preapproved")
NativeStyle("ivory")
local completeTiles = C_Map.GetMapArtLayerTextures
C_Map.GetMapArtLayerTextures = function() return { 1234 } end
Eq(U.Client.Context(mapID), nil, "partial native artwork is not reviewable")
C_Map.GetMapArtLayerTextures = completeTiles
U.Review.Open()
local review = U.Review.view
Eq(review.mode, "native", "artwork approval opens directly to the client map")
Eq(review.tabs.preview, nil, "artwork approval has no style preview tab")
Eq(review.checks.nativeViewed, true, "client map was drawn with a position")
mock.position = nil
review.tabs.original:Click()
Eq(review.checks.referenceViewed, nil, "reference review needs a position marker")
Check(not review.approve:IsShown(), "approval remains unavailable without a position")
mock.position = { x = 0.48, y = 0.54 }
review.tabs.original:Click()
Check(not review.approve:IsShown(), "approval remains unavailable until all checks are ticked")
for _, check in pairs(review.checkboxes) do check:Click() end
Check(review.approve:IsShown(), "approval is available after both maps and all checks")
review.approve:Click()
Eq(C.Store.Get().bindings[tostring(mapID)].attestation, "user-reviewed", "approval is explicitly local")
Eq(view.cartography.style, "blocks", "automatic resolves to Painted Blocks on approved art")
Eq(view.cartography.plan.total, 49, "the prepared sheet keeps the recorded total")
Check(view.cartography.paint.active > 0 and not view.cartography.plan.native, "approval displays the prepared artwork")
review:Hide()

Section("closing the journal dismisses the review")
U.Review.Open()
Check(review:IsShown(), "review reopened")
ns.UI.CloseJournal()
Check(not review:IsShown(), "a book close dismisses the child review")
ns.UI.ShowJournal()
Check(not review:IsShown(), "reopening the book does not show a blank review")
if not view:IsShown() then profile.tabMap:Click() end

Section("original comparison, account-wide preference and approval invalidation")
view.mapButton:Click()
Check(mock.MenuClick("Show original artwork"), "the map menu exposes the original artwork")
Eq(view.cartography.paint.active, 0, "comparison removes prepared artwork")
Eq(view.cartography.plan, nil, "comparison shows plain client artwork")
view.mapButton:Click()
Check(mock.MenuClick("Map style", "Finished Map"), "the map menu contains the style choices")
Eq(C.Store.Preferred(), "finish", "style choice is saved account-wide")
Eq(view.cartography.style, "finish", "explicit style exits comparison")
ns.SetSetting("revealMap", false)
NativeStyle("finish")
ns.SetSetting("revealMap", true)
Eq(view.cartography.style, "finish", "turning full discovery back on restores the approved style")

local originalTiles = C_Map.GetMapArtLayerTextures
C_Map.GetMapArtLayerTextures = function(id, layer)
    local tiles = originalTiles(id, layer)
    if id == mapID and tiles then tiles[1] = tiles[1] + 1 end
    return tiles
end
mock.fire("ZONE_CHANGED_NEW_AREA")
NativeStyle("finish")
Eq(view.cartography.reason, "map-art-changed", "the reader can tell why approval is stale")
Eq(C.Store.Preferred(), "finish", "a stale approval does not reset the style preference")
C_Map.GetMapArtLayerTextures = originalTiles

mock.explored[mapID] = {
    { fileDataIDs = {4567}, textureWidth = 32, textureHeight = 32, offsetX = 50, offsetY = 50 },
}
mock.fire("MAP_EXPLORATION_UPDATED")
Eq(view.cartography.reason, "map-art-changed", "an exploration texture change invalidates approval")
mock.explored[mapID] = nil

local before = GetBuildInfo
GetBuildInfo = function()
    local version, _, date, interface = before()
    return version, "changed", date, interface
end
view:Refresh()
Eq(view.cartography.reason, "map-art-changed", "a client build change also invalidates approval")
GetBuildInfo = before
view:Refresh()
local paint = view.cartography.paint
local first = paint.base[1]
local setTexture = first.SetTexture
first.cartographyPath = nil
first.SetTexture = function() return false end
view:Refresh()
Eq(view.cartography.reason, "asset-load-failed", "a failed prepared texture is reported")
NativeStyle("finish")
first.SetTexture = setTexture
view:Refresh()
view.mapButton:Click()
Check(mock.MenuClick("Mulgore (1)"), "the original map navigation remains available")
NativeStyle("finish")
Eq(C.Store.Preferred(), "finish", "unsupported maps preserve the selected style")
Eq(record.heat[mapID][0], 9, "the source sighting table is unchanged")

Section("Painted Blocks draws the full native grid across the paper folds")
local grid, gridTotal = {}, 0
for row = 0, 49 do
    for column = 0, 49 do
        local count = ({ 1, 8, 32 })[(row + column) % 3 + 1]
        grid[row * 50 + column] = count
        gridTotal = gridTotal + count
    end
end
record.heat[1412] = grid
view.mapButton:Click()
Check(mock.MenuClick("Map style", "Painted Blocks"), "the menu selects Painted Blocks without a precinct pack")
NativeStyle("blocks")
Eq(view.cartography.plan.cellCount, 2500, "every source cell is drawn")
Eq(#view.cartography.plan.commands, 2500, "distinct cell bands retain all of their boundaries")
Eq(view.cartography.plan.total, gridTotal, "drawing the whole grid keeps the recorded total")
Check(view.cartography.paint.active >= 2500 and view.cartography.paint.active <= 3200,
    "the paper folds fit the grid without discarding cells")

record.heat[1412] = { [0] = 32 }
ns.SetSetting("flatSheets", true)
view:Refresh()
local corner = view.cartography.paint.over[1]
Check(math.abs(corner:GetWidth() - view.box.w / 50) < 1e-6,
    "a translucent grid cell does not overlap adjacent cells on flat paper")

local future = { schema = 999, preferred = "blocks", bindings = {} }
_G.AdventurersDiaryCartographyDB = future
Check(not C.Store.SetPreferred("ivory"), "newer settings are read-only")
Eq(_G.AdventurersDiaryCartographyDB, future, "unknown settings are preserved unchanged")
