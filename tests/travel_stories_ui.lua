local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section
local ns = T.Boot()
local Travel, J, Diary, Pad = ns.TravelStories, ns.Journey, ns.UI.YourDiary, ns.UI.Pad
local map, start = 1412, mock.now - 3 * ns.DAY
local camp, ford = "Greywind Camp", "Stonebrook Ford at the Foot of the Mountains"
local j = J.Begin(ns.ownGUID, start - 60, 17, map)
local x, y = 0.61, 0.51

local function Point(t, px, py, place)
    local width, height = J.MapYards(map)
    return { t = t, mapID = map, level = 17, x = px, y = py, wx = px * width, wy = py * height, place = place }
end

local function Walk(t, bend, foes)
    local first = Point(t, x, y, camp)
    local middle = Point(t + 15, x + 0.04, y + bend, camp)
    local last = Point(t + 30, x + 0.08, y, ford)
    j.segments[#j.segments + 1] = { kind = "road", mapID = map, from = first.t, to = last.t,
        pts = { first.x, first.y, middle.x, middle.y, last.x, last.y }, levelFrom = 17, levelTo = 17 }
    return Travel.Add(j, first, last, { mode = "foot", continuous = true, covered = true, firstArrival = not foes,
        trace = Travel.Trace({ first, middle, last }), foes = foes })
end
local first = Walk(start, 0.045)
local later = Walk(start + ns.DAY, -0.055, { count = 3, name = "Spinecrest Raider", level = 24 })

local function CardTextures(view)
    local chart, ink = {}, {}
    for _, region in ipairs(mock.frames) do
        if region.parent == view.sheet and region.frameType == "Texture" and region:IsShown() then
            local file = region.recorded.calls.SetTexture
            if file and type(file[1]) == "number" and math.floor(file[1] / 100) == map then
                chart[#chart + 1] = region.recorded
            elseif region.recorded.layer == "ARTWORK" and region.recorded.sublevel == 2 then
                ink[#ink + 1] = region.recorded
            end
        end
    end
    return chart, ink
end

local function HasStock(view)
    for _, region in ipairs(mock.frames) do
        local file = region.recorded.calls.SetTexture
        if region.parent == view.sheet and region:IsShown() and file and file[1] == ns.Style.JOURNAL_ART.parchment then
            return true
        end
    end
    return false
end

Section("a marked crossing opens earlier and later routes on the same chart crop")
ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
local page, book = ns.UI.JourneyPage(), ns.UI.JournalFrame()
local function Find(kind, rec, includeContext)
    for i, plate in ipairs(page.plates) do
        if plate:IsShown() then
            for _, mark in ipairs(plate:Marks()) do
                if mark.what == kind and (includeContext or mark.frame.action) then
                    for _, moment in ipairs(mark.frame.spot.list) do
                        local spec = ns.JourneyRecap.MOMENTS[kind]
                        local source = spec and moment[spec.field] or moment.call
                        if not rec or source == rec or (source and source.customOf == rec)
                            or (includeContext and moment.travel == rec) then
                            return i, mark, plate
                        end
                    end
                end
            end
        end
    end
end
local index, mark, plate
for _, tab in ipairs(T.DiaryPages(page)) do
    T.OpenDiaryPage(page, tab.i, tab.k)
    index, mark, plate = Find("travel", later)
    if mark then break end
end
Check(mark ~= nil, "the walk should have an actionable map mark")
local entry, piece, offset = page.open, page.piece, page.entries.offset
mark.frame.scripts.OnMouseUp(mark.frame, "LeftButton")
local view = Travel.View()
Check(view and view:IsShown(), "the route mark did not open the reading sheet")
Eq(view.heading:GetText(), "The road to " .. ford, "the selected destination is shown")
Check(view.summary:GetText():find("without entering combat", 1, true), "the uninterrupted crossing facts are missing")
Check(view.foes:GetText():find("3 hostile creatures", 1, true), "the verified creature count is missing")
Check(view.last:IsShown() and view.current:IsShown() and view.last:GetText() ~= view.current:GetText(),
    "each drawn approach should have its own date")
Check(view.sheet:GetWidth() >= 400 and view.sheet.recorded.height >= 200 and view.sheet.recorded.height < 510, "the route story fits the journal")
local chart, ink = CardTextures(view)
Check(#chart >= 2, "both approaches print the recorded map beneath the route")
Check(#ink > 0 and chart[1].layer == ink[1].layer and chart[1].sublevel < ink[1].sublevel,
    "the route stays legible above the terrain")
local crops = { {}, {} }
local panelMasks = {}
for _, tile in ipairs(chart) do
    local side = tile.points[1].args[3] < 0 and 1 or 2
    local uv = tile.calls.SetTexCoord
    local key = table.concat({ tile.calls.SetTexture[1], uv[1], uv[3] }, ":")
    crops[side][key] = true
    Check(tile.masks and #tile.masks == 1 and not tile.masks[1].recorded.calls.SetTexCoord,
        "the terrain feathers into the paper with the full mask")
    panelMasks[side] = panelMasks[side] or tile.masks[1]
    Eq(tile.masks[1], panelMasks[side], "each terrain tile uses its own panel's edge")
end
Check(panelMasks[1] ~= panelMasks[2], "each approach has its own feathered edge")
for _, side in ipairs({ 1, 2 }) do
    Check(next(crops[side]), "the comparison prints on both halves of the card")
end
local shared
for key in pairs(crops[1]) do
    if crops[2][key] then shared = true; break end
end
Check(shared, "both panels start from the same part of the source chart")
view.back:Click()
Check(not view:IsShown(), "clicking put away closes the sheet")
Eq(page.open, entry, "reading the road moved the open entry")
Eq(page.piece, piece, "reading the road changed the open sitting")
Eq(page.entries.offset, offset, "reading the road scrolled the contents")

Section("controller focus follows the short and full map marks")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Pad.Top().EnterMarks(index)
Check(Pad.Top().focus:Focus(mark.key, "marks"), "the pad could not reach the road")
Press("PAD1")
Eq(Pad.Top().key, "travel-story", "A did not read the road")
Press("PAD2")
Check(not view:IsShown(), "B did not put the sheet away")
Eq(Pad.Top().focus:Current().key, mark.key, "putting the sheet away lost the selected road")
Diary.OpenFull(map, entry)
local focus = Pad.Top().focus
local full
for _, item in ipairs(focus.groups.full.items) do
    if item.frame.what == "travel" and item.action then full = item; break end
end
Check(full ~= nil, "the whole map lost the story action")
focus:Set(full)
Press("PADLSTICK")
Check(view:IsShown(), "the whole map shortcut did not read the road")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, full.key, "returning moved focus away from the road")
mock.mapID, mock.position = map, { x = 0.2, y = 0.2 }
local roadPrompt
for _, prompt in ipairs(Pad.Top().legend()) do
    if prompt[1] == "PAD4" then roadPrompt = prompt[2] end
end
Eq(roadPrompt, "Add a road note", "Y describes the action at the selected historical road")
Press("PAD4")
local form = Diary.CardSheet.View()
Eq(form.kind, "travelnote", "Y opens the note even when the current character is somewhere else on the same map")
form.another:Click()
Check(form.list:IsShown() and not form.rows, "Choose another still reaches the ordinary picker")
form.cancel:Click()

Section("add and read a note from the recorded road")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = false, false, {}
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
T.OpenDiaryPage(page, entry, piece)
index, mark, plate = Find("travel", later)
local nx, ny = x + 0.04, y - 0.055
local function PickAt(px, py)
    local sheet, slot = plate.sheet, plate.slot
    sheet.GetCenter = function() return 500, 400 end
    local pageX, pageY = plate:OnPage(px, py)
    local zoom = plate.scale or 1
    mock.pointer = { 500 + (pageX - slot.x - slot.w / 2) * zoom,
        400 + (slot.y + slot.h / 2 - pageY) * zoom }
    mock.contextMenu = nil
    local clip = plate.clip
    clip.scripts.OnMouseUp(clip, "RightButton")
    Check(mock.contextMenu and mock.contextMenu.children[1], "the map offered no custom event")
end
PickAt(nx, ny + 0.002)
Eq(mock.contextMenu.children[1].text, "Add a road note", "the road's action leads the map menu")
Check(mock.MenuClick("Add a road note"), "the mouse can open the note directly")
local picker = Diary.CardSheet.View()
Eq(picker.kind, "travelnote", "the existing road note form opens without the picker")
Check(plate.ringAt and math.abs(plate.ringAt.y - ny) < 0.002, "the map ring shows the snapped location")
local clicked = picker.where
picker.another:Click()
Eq(plate.ringAt.y, clicked.y, "the generic picker ring returns to the click position")
picker.cancel:Click()
PickAt(nx, ny + 0.002)
Check(mock.MenuClick("Add a road note"), "the road note can be opened again")
local chosen = plate.ringAt
local words = "Waited behind the tree until the patrol turned."
picker.rows[1].box:SetText(words)
local road = table.remove(j.segments, 2)
J.Touch()
picker.save.scripts.OnClick(picker.save)
Eq(j.custom[1].x, chosen.x, "a road settling during editing cannot move the pinned note")
Eq(j.custom[1].description, words, "the note survives a provisional road changing while the form is open")
j.segments[2] = road
J.Touch()
ns.UI.RefreshJourneyPage(false)
local _, note = Find("travelnote")
Check(note ~= nil, "the authored road note has no linked mark")
note.frame.scripts.OnMouseUp(note.frame, "LeftButton")
Eq(picker.rows[1].box:GetText(), words, "reading the note lost its authored words")
picker.cancel:Click()

Section("one recorded approach prints a map and missing art leaves a readable route")
ns.SetSetting("flatSheets", true)
Travel.Open(first)
chart, ink = CardTextures(view)
Check(#chart > 0 and #ink > 0 and not view.last:IsShown(), "a single approach uses the chart too")
for _, tile in ipairs(chart) do
    Eq(#tile.masks, 1, "reopening a single route does not stack masks on reused tiles")
    Check(tile.masks[1] == chart[1].masks[1], "reused tiles follow the single chart")
end
Check(HasStock(view), "flat paper still shows its grain")
ns.Style.SetGrain(0)
Travel.Open(first)
Check(not HasStock(view), "turning off paper texture hides the painted stock")
ns.Style.SetGrain(100)
ns.SetSetting("flatSheets", false)
local mapArt = mock.mapArt[map]
mock.mapArt[map] = nil
Travel.Open(first)
chart, ink = CardTextures(view)
Check(#chart == 0 and #ink > 0, "newly unavailable map art cannot leave old tiles under the route")
mock.mapArt[map] = mapArt
Travel.Open(first)

Section("an arrival with no verified approach reads without route sketches")
local only = Travel.Add(j, nil, Point(later.t + 15, x + 0.08, y, ford), {})
Travel.Open(only)
Eq(view.heading:GetText(), "Arrival at " .. ford, "an arrival has its own heading")
Eq(view.summary:GetText(), "You reached " .. ford .. ".", "the card states the arrival on its own")
Check(not view.last:IsShown() and not view.current:IsShown(), "no comparison is drawn across the gap")
chart, ink = CardTextures(view)
Check(#chart == 0 and #ink == 0, "the arrival clears the previous map and route")
view.back:Click()

Section("two approaches on one day remain distinguishable")
local sameDay = Walk(start + ns.DAY + 120, 0.045)
Travel.Open(sameDay)
Eq(view.last:GetText(), "Earlier approach", "the earlier road has a distinct label")
Eq(view.current:GetText(), "This approach", "the selected road has a distinct label")
view.back:Click()

Section("a routine fight is a map annotation with no reading sheet")
local routine = Travel.Add(j, nil, Point(later.from + 12, x + 0.025, y - 0.04, camp),
    { fought = true, fightOnly = true })
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(routine.t), "the road can be opened on its recorded day")
Check(not Find("travelcombat", routine, true), "the routine fight is absent from the chapter's highlight plates")
page.routeLink:Click()
local combatRow
for _, item in ipairs(page.items) do
    if item.routeKey and item.text:find("Combat", 1, true) then combatRow = item; break end
end
Check(combatRow, "the Day map names combat beneath the matching visit")
local _, marker = Find("travelcombat", routine, true)
Check(marker and not marker.frame.action, "the annotated point has no story action")
combatRow.action()
Check(page.routeMap.moment and page.routeMap.moment.travel == routine, "the context row can still locate the observed fight")
Check(not view:IsShown(), "reading the itinerary left the travel sheet closed")
page.routeBack:Click()

Section("mark the intended observed fight from a shared Day map marker")
local fights = {
    { t = routine.t + 1, mapID = map, x = routine.x, y = routine.y, level = 17, observedFight = true,
        name = "Spinecrest Raider" },
    { t = routine.t + 2, mapID = map, x = routine.x, y = routine.y, level = 17, took = 97,
        estimatedPct = 3, name = "A target that never attacked" },
}
j.closeCalls = fights
j.sittings = ns.Sittings.Lines({
    { from = start, to = start + 30 },
    { from = later.from, to = later.t + 16 },
    { from = sameDay.from, to = sameDay.t + 16 },
})
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(routine.t), "the chapter containing the fights opens")
Check(not Find("fightcontext", fights[1]), "observed fights stay off the highlight plates")
page.routeLink:Click()
local _, fightMark = Find("fightcontext", fights[1])
Check(fightMark and fightMark.frame.action, "the Day map can mark a recorded fight")
Eq(fightMark.frame.action.label, "Mark as Close Call", "the mark advertises the action")
Eq(#fightMark.frame.spot.list, 2, "the nearby fights share one mark")
local tip = fightMark.frame.tip()
Eq(tip[1][1], "Combat", "the tooltip describes context without claiming a close call")
Check(not tip[3][1]:find(fights[2].name, 1, true), "a meter target is not described as an attacker")

fightMark.frame.scripts.OnMouseUp(fightMark.frame, "LeftButton")
local choices = mock.contextMenu.children
Check(choices[2].text ~= choices[3].text, "fights in the same minute are distinguishable")
Check(mock.MenuClick(choices[3].text), "the mouse can choose either fight on one marker")
local function Row(key)
    for _, row in ipairs(form.rows) do
        if row.field.key == key then return row end
    end
end
Eq(form.rec.customOf or form.rec, fights[2], "the chosen record is the one being marked")
Eq(Row("pct").box:GetText(), "", "damage dealt never fills health left")
Row("description").box:SetText("This draft should be discarded.")
form.cancel:Click()
Check(fights[2].custom == nil, "cancelling never changes the saved fight")
Check(page.routeScope:IsShown(), "the Day map offers a chapter scope")
page.routeScope:Click()
Check(page.routeMap.chapterOnly, "the route is scoped to the chapter")
_, fightMark = Find("fightcontext", fights[1])
Check(fightMark and fightMark.frame.action, "the chapter map also offers the marking action")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local fightItem
for _, item in ipairs(Pad.Top().focus.groups.full.items) do
    if item.frame == fightMark.frame then fightItem = item; break end
end
Check(fightItem, "the shared Day map mark is reachable with a controller")
Pad.Top().focus:Set(fightItem)
Press("PADLSTICK")
Eq(Pad.Top().key, "menu", "the controller can choose a fight from the shared marker")
Check(Pad.Menu.Pick(2), "the controller menu offers the first recorded fight")
Eq(form.rec.customOf or form.rec, fights[1], "the controller picked the intended fight")
Eq(Row("pct").box:GetText(), "", "health defaults to blank")
form.save:Click()
Check(not ns.CloseCalls.ContextOnly(fights[1]), "save marks the fight with both optional fields blank")
Check(ns.CloseCalls.ContextOnly(fights[2]), "save leaves the other fight as context")
Check(page.routeMap and page.routeMap.chapterOnly, "marking a close call preserves the chapter map scope")

mock.pad.ui, mock.pad.enabled, mock.pad.devices = false, false, {}
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
local _, remaining = Find("fightcontext", fights[2])
local selected = remaining.frame.spot.list[1]
Check(Diary.SelectRouteVisit(page.routeMap.index, selected), "the recorded fight can be selected on the map")
_, remaining = Find("fightcontext", fights[2])
remaining.frame.scripts.OnMouseUp(remaining.frame, "LeftButton")
Eq(form.rec.customOf or form.rec, fights[2], "the now-unambiguous marker opens the recorded fight directly")
Eq(Row("description").box:GetText(), "", "cancelled text is not reopened")
Row("description").box:SetText("The patrol caught me after the turn.")
local t, px, py = fights[2].t, fights[2].x, fights[2].y
form.save:Click()
local saved = ns.Custom.Read(fights[2])
Eq(saved.description, "The patrol caught me after the turn.", "the optional note survives the refresh")
Eq(saved.pct, nil, "blank health stays blank after saving")
Eq(saved.t, t, "marking keeps the original time")
Eq(saved.mapID, map, "marking keeps the original map")
Eq(saved.x, px, "marking keeps the original x")
Eq(saved.y, py, "marking keeps the original y")
local selectedAfter = page.routeMap and page.routeMap.moment
Check(selectedAfter and selectedAfter.kind == "close" and selectedAfter.call.customOf == fights[2],
    "the map retains the selected fight when its marker changes")
