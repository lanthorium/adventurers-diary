local T = ...
local mock, F = T.mock, T.F
local Check, Eq, Section = T.Check, T.Eq, T.Section
local ns = T.Boot()
local J, Diary, Pad = ns.Journey, ns.UI.YourDiary, ns.UI.Pad
local home, away = 1412, 1413
local day = os.time({ year = 2026, month = 11, day = 18, hour = 12 })
local otherDay = day + T.DAY
local first, unmapped, third, fourth = day, day + 600, day + 1200, day + 1800
mock.now = otherDay + 600
mock.SetUnit("player", F.Like(F.SELF, { level = 11 }))
local j = J.Begin(F.SELF.guid, first, 10, home)
J.Level(j, 11, otherDay, { mapID = home, x = 0.45, y = 0.55 })

local function Stop(at, mapID, name)
    j.segments[#j.segments + 1] = { kind = "stop", from = at, to = at + 90, seconds = 90,
        mapID = mapID, x = 0.45, y = 0.55, subZone = name, levelFrom = 10, levelTo = 10 }
end
Stop(first, home, "Red Rocks")
Stop(third, home, "Bloodhoof Village")
j.segments[#j.segments + 1] = { kind = "road", from = third + 90, to = third + 180, mapID = home,
    pts = J.PackPoints({ 0.35, 0.50, 0.55, 0.60 }), levelFrom = 10, levelTo = 10 }
Stop(fourth, away, "The Crossroads")
Stop(otherDay, home, "Camp Narache")
j.finales = { { t = unmapped, title = "The Forgotten Well", n = 2, level = 10 } }
j.sittings = ns.Sittings.Lines({
    { from = first, to = first + 90 }, { from = unmapped, to = unmapped + 90 },
    { from = third, to = third + 180 }, { from = fourth, to = fourth + 90 },
    { from = otherDay, to = otherDay + 90 },
})
J.Touch()
ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
local page = ns.UI.JourneyPage()

local function Find(key)
    for i, item in ipairs(page.items) do
        if item.chapterKey == key then return item, i end
    end
end

local function ReadRow(key)
    local item, i = Find(key)
    Check(item, "there is a row for " .. key)
    page.entries:Reveal(i)
    page.entries:RowOf(i):Click()
end

local function Day()
    return page.recap.entries[page.open]
end

Section("the reader keeps the map with the left bookmarks")
local function Anchor(frame)
    local args = frame.recorded.points[1].args
    return args[3], -args[4], frame.recorded.points[1].point
end
local function Top(frame)
    local args = frame.recorded.points[1].args
    return -(args[4] or args[2])
end
local book = ns.UI.Journal.BOOK
local function CheckHeader(wide)
    local entries, dateLink, chapter, level, map = page.dayHistory, page.dateTab, page.order, page.orderCurrent, page.routeLink
    for _, button in ipairs({entries, dateLink, chapter, level, map}) do
        Check(button:IsShown(), "all reader controls are visible")
    end
    local icons = {}
    for _, tab in ipairs({ dateLink, chapter, level, map }) do
        local texture = tab.icon:GetTexture()
        Check(texture and not icons[texture], "each diary tab has its own icon")
        icons[texture] = true
    end
    local dateX, dateY = Anchor(dateLink)
    local levelX, levelY = Anchor(level)
    Check(dateX >= -16 and levelX >= -16 and dateX < 0 and levelX < 0, "both tabs begin on the exposed cover")
    Check(dateX + dateLink:GetWidth() >= 0 and levelX + level:GetWidth() <= book.LEFT_X,
        "the tabs join the leaf and leave rubric marks and scroll hit areas clear")
    Check(dateY + dateLink:GetHeight() < Top(chapter) and Top(chapter) + chapter:GetHeight() < levelY,
        "Date and Chapter sit above Level with separate hit areas")
    local entriesX, _, entriesPoint = Anchor(entries)
    local mapX, mapY, mapPoint = Anchor(map)
    Check(entriesPoint == "TOPRIGHT" and entriesX <= book.LEFT_X + book.LEFT_W, "Entries is on the left leaf")
    Check(mapPoint == "TOPLEFT" and mapX == dateX and mapX + map:GetWidth() <= book.LEFT_X,
        "the map bookmark joins the other tabs without covering the reading column")
    Check(levelY + level:GetHeight() < mapY, "the map bookmark sits below Level with its own hit area")
    local rightX, rightTop = Anchor(page.rightOrigin)
    local scale = page.right:GetScale()
    Eq(rightTop, ns.UI.Journal.CONTENT.TOP, "the plates use the normal top margin")
    Check(rightX >= 404 and rightX + page.right:GetWidth() * scale <= 852.01, "the plates stay within the facing leaf")
    Check(rightTop + page.right:GetHeight() * scale <= 536.01,
        "the shifted prints still fit above the foot")
    local left = page.entries.recorded.points[1].args[1]
    Check(left >= 42 and left + page.entries:GetWidth() <= 348, "the story list clears the trim and binding")
    Eq(entries:GetText(), "Entries", "the archive is named plainly")
    Eq(dateLink:GetText(), "Date", "Date keeps its place on the index")
    Eq(chapter:GetText(), "Chapter", "the chapter reader label fits its own thumb tab")
    Eq(level:GetText(), "Level", "Level keeps its place on the index")
    Eq(map:GetText(), "Map", "the short tab label fits beside Date and Level")
    Check(not map.current, "the map action is distinct from the selected reading mode")
    Check(level.current and not dateLink.current and level.selection:IsShown(), "the active tab is marked independently of controller focus")
    Check((not not map.shortened) == wide, "long labels use the available width and retain a tooltip")
end
CheckHeader(false)
page.routeLink:GetScript("OnEnter")(page.routeLink)
Check(GameTooltip.shown and GameTooltip.text == "Open map", "the bookmark names its action on hover")
page.routeLink:GetScript("OnLeave")(page.routeLink)
local mapLabel = page.routeLink.label
local mapWidth = mapLabel.GetUnboundedStringWidth
mapLabel.GetUnboundedStringWidth = function() return 400 end
ns.UI.RefreshJourneyPage(true)
CheckHeader(true)
mapLabel.GetUnboundedStringWidth = mapWidth
local currentLabel = page.orderCurrent.label
local currentWidth = currentLabel.GetUnboundedStringWidth
currentLabel.GetUnboundedStringWidth = function() return 270 end
ns.UI.RefreshJourneyPage(true)
CheckHeader(false)
Check(page.orderCurrent.shortened, "an exceptionally wide current label is fitted")
page.orderCurrent:GetScript("OnEnter")(page.orderCurrent)
Check(GameTooltip.shown and GameTooltip.text == "Level", "the full selected-mode label is still available on hover")
page.orderCurrent:GetScript("OnLeave")(page.orderCurrent)
currentLabel.GetUnboundedStringWidth = currentWidth
ns.UI.RefreshJourneyPage(true)

Section("the diary heading makes room for wrapped names")
do
    local normalTop = Top(page.entries)
    local nameHeight = page.name.GetStringHeight
    page.name.GetStringHeight = function() return 56 end
    ns.UI.RefreshJourneyPage(false)
    Check(Top(page.entries) >= Top(page.name) + 56 + 6, "the story clears the wrapped name")
    Eq(Top(page.routeLink), Diary.THUMB_TABS.top + 3 * (Diary.THUMB_TABS.height + Diary.THUMB_TABS.gap),
        "the map bookmark stays in its slot when the heading grows")
    Check(page.entries:GetHeight() + Top(page.entries) <= book.BOOK_H - Diary.HEAD.bottom,
        "the resized list keeps its footer clearance")
    page.name.GetStringHeight = nameHeight
    ns.UI.RefreshJourneyPage(false)
    Eq(Top(page.entries), normalTop, "a short heading gives the reading space back")
end

Section("related pages return to the open level and sitting")
do
    local History = Diary.MemoryHistory
    Diary.OpenPiece(1, 2)
    local level = Day().level
    local sitting = page.piece
    page.entries:SetOffset(page.rubrics[page.open])
    local offset = page.entries.offset
    Check(not page.daily and level ~= nil and sitting ~= nil, "the link starts in a particular By Level sitting")
    local dated = Diary.OutingAt(otherDay)
    local function Related()
        return History.Item("Small Brown Pouch", { { key = "traded", at = otherDay, words = "You traded it." } })
    end
    Check(History.Open(Related), "a related checkpoint is available from By Level")
    History.View().rows:RowOf(1):Click()
    Check(page.daily and Day() == dated, "the checkpoint opens its dated entry")
    ReadRow("related-back")
    Check(not page.daily and Day().level == level, "Back restores By Level instead of leaving the dated entry open")
    Eq(page.piece, sitting, "Back opens the same sitting")
    Eq(page.entries.offset, offset, "Back restores the list position")
    local restored = History.View()
    Check(restored and restored.rows.data[1].key == "traded", "Back reopens the related checkpoint list")
    restored.back:Click()

    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    Pad.Opened(ns.UI.JournalFrame())
    local catcher = Pad.Catcher(ns.UI.JournalFrame())
    local function Press(key)
        mock.PadPress(catcher, key, true)
        mock.PadPress(catcher, key, false)
    end
    Check(History.Open(Related), "the same checkpoint opens with the controller active")
    Check(Pad.Scope("memoryHistory").focus:Focus("traded", "pages"), "the controller can focus the checkpoint")
    Press("PAD1")
    Check(page.daily, "controller opens the dated entry")
    Press("PAD2")
    Check(not page.daily and Day().level == level and page.piece == sitting, "controller Back restores the level sitting")
    Eq(Pad.Scope("memoryHistory").focus:Current().key, "traded", "controller Back restores checkpoint focus")
    Press("PAD2")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
end

Section("dated photo layouts fit the shape of what was recorded")
do
    local function Plan(w, h)
        local mapW, mapH = ns.UI.JourneyPlate.LayerSize(home)
        return { mapID = home, x0 = 0.2, y0 = 0.2, x1 = 0.2 + w / mapW, y1 = 0.2 + h / mapH }
    end
    local portrait = Diary.PhotoLayout({ Plan(40, 190) }, "F")[1]
    local panorama = Diary.PhotoLayout({ Plan(190, 40) }, "F")[1]
    local postcard = Diary.PhotoLayout({ Plan(12, 17) }, "L")[1]
    Check(portrait.h > portrait.w and panorama.w > panorama.h, "the two trips get different crops")
    Check(postcard.w < panorama.w and postcard.h < portrait.h, "a quiet stop gets a smaller print")
    Check(postcard.x > postcard.cap.x and postcard.y + postcard.h < postcard.cap.y,
        "a quiet stop has an off-center print with its caption below and to the left")
    Check(not Diary.PhotoLayout({ Plan(500, 40) }, "F"), "reject a cut that cannot hold the footprint")
    local contacts = Diary.PhotoLayout({ Plan(12, 17), Plan(40, 50), Plan(190, 35) }, "LLF")
    Check(contacts and contacts[1].y < contacts[3].y and contacts[2].y < contacts[3].y
        and contacts[1].light and contacts[2].light, "small early stops leave a wide later print")

    local stop, crossing = Plan(24, 29), Plan(215, 46)
    for _, order in ipairs({ { stop, crossing, "LF", 1 }, { crossing, stop, "FL", 2 } }) do
        local slots = Diary.PhotoLayout({ order[1], order[2] }, order[3])
        Check(slots and slots[1].y < slots[2].y, "mixed formats keep the order of the outing")
        local small, wide = slots[order[4]], slots[3 - order[4]]
        Check(small.w < wide.w / 2 and small.w < small.h * 1.5 and small.light,
            "the stop uses a compact print beside its caption while the crossing spans the page")
        Check(Diary.Holds(stop, small) and Diary.Holds(crossing, wide),
            "the compact and panoramic prints both contain the recorded footprint")
    end
end

Section("named turns cross dates while the story and chapter contents follow the reader")
page.order:Click()
Check(page.daily, "the Chapter tab opens the chronological reader")
Eq(page.orderCurrent:GetText(), "Chapter", "Chapter remains visible as the selected mode")
Eq(page.order:GetText(), "Level", "Level stays discoverable as the other mode")
Check(Top(page.dateTab) < Top(page.orderCurrent) and Top(page.orderCurrent) < Top(page.order),
    "Date, Chapter and Level keep their places after switching")
Eq(Day().day, ns.DayStart(day), "switching follows the open sitting instead of the related date visited earlier")
Check(Diary.OpenOutingAt(otherDay), "open the date with a single outing")
Eq(page.piece, 1, "a single outing opens directly")
Check(not Find("chapter-contents"), "one chapter does not acquire a contents list")
Check(page.plates[1].atlas and page.plates[1].turn ~= 0, "the dated print lies at its own angle")
Eq(page.plates[1].mapID, home, "the inset uses the recorded map")
local preview = page.plates[1]
Eq(preview.slot, Diary.PHOTO_LAYOUTS.postcard[1], "the quiet outing opens on the off-center print")
Check(preview.outline and #preview.outline > 4, "the preview trims its corners when the recorded stop fits")
local slot = preview.slot
local width, height = slot.w - 2 * slot.pad, slot.h - 2 * slot.pad
Check(preview.clip:GetWidth() > width and preview.clip:GetHeight() > height,
    "the turned art fits inside the axis-aligned clip")
Eq(preview.atlasMask:GetRotation(), preview.turn, "the cutout mask follows the map's turn")
Eq(preview.atlasMask:GetWidth(), width, "the mask keeps the unturned art width")
Eq(preview.atlasMask:GetHeight(), height, "the mask keeps the unturned art height")
Check(preview.counts.photoEdge > 0 and preview.counts.photoShadow > 0 and preview.counts.photoMounts > 0,
    "a dated preview has exposed print stock, contact shadow, and a mount")
local cursorScreen = preview.CursorScreen
local function Aim(x, y)
    local px, py = preview:SheetToPage(x, y)
    local mx, my = preview.sheet:GetCenter()
    preview.CursorScreen = function()
        return (mx or 0) + px - (slot.x + slot.w / 2), (my or 0) + slot.y + slot.h / 2 - py
    end
end
Aim(slot.pad + 1, slot.pad + 1)
Check(not preview:MapAtCursor() and not preview:MapAtCard(slot.pad + 1, slot.pad + 1),
    "the cutaway has no map point by mouse or controller")
local clicks = 0
local function Click() clicks = clicks + 1 end
preview:Release("LeftButton", Click)
Eq(clicks, 0, "clicking the cutaway does not open the preview")
Aim(slot.w / 2, slot.h / 2)
Check(preview:MapAtCursor() and preview:MapAtCard(slot.w / 2, slot.h / 2), "the map center remains reachable")
preview:Release("LeftButton", Click)
Eq(clicks, 1, "clicking the visible map opens the preview")
local lobe
for _, vertex in ipairs(preview.outline) do
    local x, y = vertex[1] * 0.997 + slot.w / 2 * 0.003, vertex[2] * 0.997 + slot.h / 2 * 0.003
    local px, py = preview:SheetToPage(x, y)
    if math.abs(px - slot.x - slot.w / 2) > width / 2 or math.abs(py - slot.y - slot.h / 2) > height / 2 then
        Aim(x, y)
        if preview:MapAtCursor() then lobe = true; break end
    end
end
Check(lobe, "the visible turned corner outside the old clip is still reachable")
preview.CursorScreen = cursorScreen
local window = preview.window
local plan = preview.plan
preview.canTurnMask = false
preview:Draw(preview.data, preview.entry, window, { preview = plan })
Check(not preview.outline and preview.turn ~= 0 and not preview.atlasMask:IsShown(),
    "without mask rotation the tilted photo uses a reachable rectangle")
preview.canTurnMask = true
preview:Draw(preview.data, preview.entry, window, {
    preview = { x0 = window[1], x1 = window[1], y0 = window[2], y1 = window[2] },
})
Check(not preview.outline, "the preview stays rectangular if a recorded point would be cut off")
Check(preview:MapAtCard(slot.pad + 1, slot.pad + 1), "the fallback keeps the recorded corner reachable")
Check(not preview:MapAtCard(slot.pad - 1, slot.pad + 1), "a rectangular print still rejects the margin")
preview:SetSlot(slot, true)
preview:Draw(preview.data, preview.entry, window)
Eq(preview.turn, 0, "a full atlas on the reused plate is upright")
Check(not preview.atlasMask:IsShown(), "the full atlas releases the preview's mask")
Check(not preview.counts.photoEdge and not preview.counts.photoShadow and not preview.counts.photoMounts,
    "reusing a photo for the full atlas drops its stock, shadow, and mount")
ns.UI.RedrawJourneyPage()
ns.SetSetting("flatSheets", true)
ns.UI.RedrawJourneyPage()
Check(page.plates[1].turn == 0 and page.plates[1].outline, "flat paper keeps the cutout but straightens it")
Check(page.plates[1].counts.photoEdge > 0 and page.plates[1].counts.photoMounts > 0
    and page.plates[1].counts.photoShadow == 0, "flat paper keeps the mounted stock lying flush")
ns.SetSetting("flatSheets", false)
ns.UI.RedrawJourneyPage()

Section("dated prints can touch on their blank stock")
do
    local function StopPlan(mapID, t)
        return { mapID = mapID, t = t, cx = 0.45, cy = 0.55, light = true, moments = {},
            x0 = 0.442, x1 = 0.458, y0 = 0.541, y1 = 0.559 }
    end
    local e = { kind = "day", from = first, to = fourth + 90,
        plates = { StopPlan(home, first), StopPlan(away, fourth) }, pattern = "LL", layout = Diary.LAYOUT[2] }
    local function DrawPair()
        for _, pool in ipairs(page.rightPools) do pool:Begin() end
        page.links = {}
        Eq(Diary.DrawPlates(e), 2, "both recorded places are drawn")
        for _, pool in ipairs(page.rightPools) do pool:Finish() end
        return page.plates[1], page.plates[2]
    end
    local a, b = DrawPair()
    Check(a.slot.frontPrint and a.outline and b.outline and a.over:GetFrameLevel() > b.over:GetFrameLevel(),
        "the overlapping corner puts the first print's rim above the second")
    Check(a.mapID == home and b.mapID == away, "the tucked photos stay in chronological order")
    local Atlas = ns.Style.Atlas
    local function Outline(plate, paper)
        local points = paper and Atlas.PaperOutline(plate.outline) or plate.outline
        local placed = {}
        for i, pt in ipairs(points) do placed[i] = { plate:SheetToPage(pt[1], pt[2]) } end
        return placed
    end
    local pa, pb = Outline(a, true), Outline(b, true)
    Check(Atlas.Intersects(pa, pb) and not Atlas.Intersects(pa, Outline(b))
        and not Atlas.Intersects(pb, Outline(a)), "visible corners meet without covering either map or its route")
    local _, bottom = a:PhotoHitSpan()
    Check(bottom < b:PhotoHitSpan(), "mouse hit regions are separate even where the stock overlaps")
    Check(a:MapAtCard(a.slot.w / 2, a.slot.h / 2) and b:MapAtCard(b.slot.w / 2, b.slot.h / 2),
        "the map centers remain reachable")

    b.canTurnMask = false
    local trail = ns.UI.InkTrail
    local paint = trail.PaintPrimitive
    local painted, repainted = {}, false
    trail.PaintPrimitive = function(prim, texture, ...)
        repainted = repainted or painted[texture] == true
        painted[texture] = true
        return paint(prim, texture, ...)
    end
    DrawPair()
    trail.PaintPrimitive = paint
    Check(not a.slot.frontPrint and a.over:GetFrameLevel() == b.over:GetFrameLevel(),
        "an unmasked print uses the roomier layout and releases the raised stock layer")
    Check(next(painted), "the accepted maps paint their route ink")
    Check(not repainted, "rejected map layouts do not repaint the route textures")
    b.canTurnMask = true
    ns.UI.RedrawJourneyPage()
end

Section("the dated chapter turns keep their labels")
Check(page.turnRule:IsShown(), "the available turn is separated from the story")
Eq(page.chapterTurns[-1]:GetText(), "Previous day", "a cross-date page turn is labeled")
Check(not page.chapterTurns[1]:IsShown(), "there is no next turn after the newest chapter")
page.chapterTurns[-1]:Click()
Eq(page.piece, 4, "a backward day turn lands on the previous day's last chapter")
Check(page.turnRule:IsShown(), "both turns share a rule above them")
Eq(page.chapterTurns[-1]:GetText(), "Previous chapter", "a same-day turn is labeled")
Eq(page.chapterTurns[-1].targetText:GetText(), "Bloodhoof Village", "the nearby chapter is named")

-- A longer translated destination must move the footer and its rule up
-- together, leaving the ink and its hit region on the parchment.
do
    local nextTurn = page.chapterTurns[1]
    Eq(nextTurn.targetText.recorded.calls.SetMaxLines[1], 2, "the turn preview leaves room for the story")
    local function Top() return -nextTurn.recorded.points[1].args[4] end
    local normalTop, normalScroll = Top(), page.entries.smooth
    local height = nextTurn.targetText.GetStringHeight
    nextTurn.targetText.GetStringHeight = function() return 38 end
    ns.UI.RefreshJourneyPage(true)
    Check(Top() < normalTop, "a wrapped destination moves the footer up")
    Check(page.entries.smooth < normalScroll, "the story leaves room for the wrapped destination")
    Check(-page.turnRule.recorded.points[1].args[4] < Top(), "the rule stays above the turns")
    Check(Top() + nextTurn:GetHeight() + 38 <= 536, "the wrapped destination clears the paper edge")
    Eq(nextTurn.recorded.calls.SetHitRectInsets[4], -38, "the wrapped destination remains clickable")
    nextTurn.targetText.GetStringHeight = height
    ns.UI.RefreshJourneyPage(true)
end
ReadRow("chapter-contents")
Check(Find("chapter:" .. first), "opening contents reveals the first chapter")
Check(Find("chapter:" .. fourth).current, "contents identifies the reading chapter")
ReadRow("chapter:" .. unmapped)
Eq(page.piece, 2, "choosing an earlier chapter lands directly on it")
Check(Find("chapter:" .. unmapped).current, "another chapter on the same day keeps the contents open")
local prose = {}
for _, item in ipairs(page.items) do prose[#prose + 1] = item.text or "" end
Check(table.concat(prose):find("The Forgotten Well", 1, true), "an unmapped chapter still tells its story")

Section("History resumes the same chapter, including after rebuilding the saved-variable view")
local heading, chapterTime
for _, item in ipairs(page.items) do
    if item.readKey == "chapter-heading" then heading = item end
    if item.readKey == "chapter-time" then chapterTime = item end
end
Eq(heading and heading.text, "The Forgotten Well", "the published title leads the dated chapter")
Eq(chapterTime, nil, "the reading starts at the named place without a clock heading")
Eq(page.dayHistory:GetText(), "Entries", "the reading page offers the date index in plain language")
local earlierKey = "day:" .. Day().day
page.dayHistory:Click()
local function SelectArchiveDay(key)
    page.archive.modeButtons.list:Click()
    local list = page.archive.list
    for i, item in ipairs(list.data) do
        if item.archiveKey == key then
            list:Reveal(i)
            list:RowOf(i):Click()
            return i, item
        end
    end
end
Check(not page.turnRule:IsShown(), "the footer is clear while History is open")
local latestKey = "day:" .. page.recap.entries[#page.recap.entries].day
page.archive.modeButtons.list:Click()
Eq(page.archive.list.data[1].archiveKey, latestKey, "the date list opens newest first")
Check(page.archive.list.data[2].current, "the date list marks the selected date")
Eq(page.archive.details.preferred, 2, "the archive shows the chapter where reading left off")
Check(page.archive.details.chapters[1].title:find("Red Rocks", 1, true), "the chapter index names a recorded place")
ns.UI.RefreshJourneyPage(false)
Check(page.dateTab.current and page.order:IsShown() and page.orderCurrent:IsShown(),
    "an unchanged refresh keeps Date selected and the reading tabs available")
Check(SelectArchiveDay(latestKey), "the newest date is selectable")
page.archive.continue:Click()
Check(not Find("chapter-contents"), "a new date starts with its own contents")
page.dayHistory:Click()
Check(SelectArchiveDay(earlierKey), "the earlier date is selectable")
Eq(page.archive.details.preferred, 2, "another date remembers chapter two")
page.archive.continue:Click()
Eq(page.piece, 2, "history resumes instead of starting over")
ns.InitDB()
ns.UI.RefreshJourneyPage(true)
Eq(page.piece, 2, "the saved chapter is used when the book opens again")
Eq("day:" .. Day().day, earlierKey, "the saved day is used when the book opens again")

Section("the Day map shows every route on the date while preserving the chapter")
Eq(page.routeLink:GetText(), "Map", "the map is available from the unmapped chapter")
local _, dateSlot = Anchor(page.dateTab)
local _, chapterSlot = Anchor(page.orderCurrent)
local _, levelSlot = Anchor(page.order)
local _, mapSlot = Anchor(page.routeLink)
local readerOffset = page.entries.offset
page.routeLink:Click()
for _, tab in ipairs({ page.dateTab, page.orderCurrent, page.order, page.routeLink }) do
    Check(tab:IsShown(), "the map keeps all four diary bookmarks visible")
end
Eq(select(2, Anchor(page.dateTab)), dateSlot, "Date stays in the same slot")
Eq(select(2, Anchor(page.orderCurrent)), chapterSlot, "Chapter stays in the same slot")
Eq(select(2, Anchor(page.order)), levelSlot, "Level stays in the same slot")
Eq(select(2, Anchor(page.routeLink)), mapSlot, "Map stays in the same slot")
Check(page.routeLink.current and page.routeLink.selection:IsShown(), "Map is marked as selected")
Check(not page.orderCurrent.current and not page.order.current, "the two reading tabs are available choices")
Check(page.routeBack:IsShown(), "the map keeps its Back link")
Eq(page.routeBack:GetText(), "Back to chapter", "the map still identifies the reading it returns to")
local atlasX, atlasTop = Anchor(page.rightOrigin)
local atlasScale = page.right:GetScale()
Check(atlasTop >= 30 and atlasTop + page.right:GetHeight() * atlasScale <= 536.01,
    "the atlas uses the height between the facing leaf's margins")
Check(atlasX >= 404 and atlasX + page.right:GetWidth() * atlasScale <= 852.01,
    "the atlas fits between the binding and fore-edge")
Check(page.plates[1].atlas and page.plates[1].look, "the day atlas keeps map zoom and pan")
Check(not page.plates[1].outline, "the full atlas retains the range of its interactive viewport")
Eq(#page.routeMap.visits, 3, "the map includes all three mapped outings on the date")
Eq(page.routeMap.visits[1].sheet.stops[1].subZone, "Red Rocks", "the opening stop belongs to the first outing")
Eq(page.routeMap.visits[2].sheet.stops[1].subZone, "Bloodhoof Village", "the later same-zone visit has its own stop")
local unmappedRow = Find("map-chapter:" .. unmapped)
Check(unmappedRow.current and unmappedRow.text:find("No route recorded", 1, true),
    "the gap does not give the initiating chapter invented coordinates")
Check(not page.routeScope:IsShown(), "only supported chapter scopes can be selected")
page.orderCurrent:Click()
Check(page.daily and not page.routeMap, "Chapter resumes reading directly from the map")
Eq(page.piece, 2, "Chapter preserves the chapter")
Eq(page.entries.offset, readerOffset, "Chapter restores the reader's scroll position")
page.routeLink:Click()
page.routeLink:Click()
Check(not page.routeMap and page.orderCurrent.current, "the selected Map bookmark returns to the reader")
page.routeLink:Click()
page.routeBack:Click()
Eq(page.piece, 2, "returning from the map keeps chapter two")
page.routeLink:Click()
ReadRow("map-chapter:" .. fourth)
Eq(page.piece, 4, "the map itinerary opens the selected chapter")
page.routeLink:Click()
Eq(page.routeMap.visits[page.routeMap.index].mapID, away, "the map starts at this chapter's recorded visit")
Eq(page.routeScope:GetText(), "This chapter", "the whole-day map offers the chapter scope")
page.routeScope:Click()
Eq(#page.routeMap.visits, 1, "the chapter scope clips out the earlier routes")
Eq(page.routeScope:GetText(), "Whole day", "the chapter map offers the whole day")
Check(not Find("map-chapter:" .. first).text:find("No route recorded", 1, true),
    "scope does not erase the itinerary's other recorded routes")
page.routeScope:Click()
Eq(#page.routeMap.visits, 3, "the whole-day scope restores the other outings")
page.routeBack:Click()
Check(not Find("chapter-route"), "the reader leaves route scopes to the Day map")
local mapNote = ns.Custom.Insert("travelnote", { description = "Waited here for the rain to stop." },
    { mapID = home, x = 0.45, y = 0.55, from = third + 90, to = third + 181 })
Check(mapNote, "setup: the third chapter has a precise road note")
ns.UI.RefreshJourneyPage(false)
Diary.TurnChapter(-1)
page.routeLink:Click()
local mapped
for _, moment in ipairs(page.routeMap.visits[page.routeMap.index].moments) do
    if moment.travelnote and (moment.travelnote.customOf or moment.travelnote) == mapNote then mapped = moment; break end
end
Check(mapped, "the chapter's recorded road note is also on the day map")
Diary.SelectRouteVisit(page.routeMap.index, mapped)
page.plates[1]:ZoomAt(1)
local zoom = page.plates[1].look.goal.f
page.routeScope:Click()
Check(page.routeMap.moment and page.routeMap.moment.t == mapped.t, "the chapter scope retains the selected road note")
Eq(page.plates[1].look.goal.f, zoom, "the shared zone retains its zoom when the scope clips the visit")
page.routeBack:Click()
page.chapterTurns[1]:Click()
page.chapterTurns[1]:Click()
Eq(page.piece, 1, "a forward date turn starts on the next day's first chapter")

Section("the gamepad can open History, restore focus, and turn chapters")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local focus = Pad.Scope("yourdiary").focus
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(focus:Focus("day-history", "left"), "Entries is controller-reachable")
Press("PADDDOWN")
Eq(focus:Current().key, "reading-date", "the controller can reach the Date tab")
Press("PADDDOWN")
Eq(focus:Current().key, "reading-order", "the controller moves next to the other reading mode")
Press("PADDDOWN")
Eq(focus:Current().key, "route-map", "down from the reading bookmark reaches Map")
Eq(focus:Current().group, "left", "Map belongs to the left bookmarks")
Eq(Pad.Scope("yourdiary").legend()[1][2], "Open map", "the controller advertises opening the map")
Check(focus:Focus("reading-date", "left"), "Date stays available")
Press("PAD1")
Eq(focus:Current().key, latestKey, "opening history focuses the current date")
Press("PAD2")
Eq(focus:Current().key, "reading-date", "Back restores the Date tab")
Press("PADDLEFT")
Eq(page.piece, 4, "D-pad left turns to the preceding chapter")
Check(focus:Focus("route-map", "left"), "the chapter's Day map is controller-reachable")
Press("PAD1")
Check(page.routeMap, "A opens the Day map")
Check(focus:Focus("reading-date", "left"), "Date stays controller-reachable on the map")
Press("PADDDOWN")
Eq(focus:Current().key, "reading-current", "down from Date reaches Chapter on the map")
Press("PADDDOWN")
Eq(focus:Current().key, "reading-order", "down from Chapter reaches Level on the map")
Press("PADDDOWN")
Eq(focus:Current().frame, page.routeLink, "down from Level reaches the visible Map bookmark")
Press("PADDUP")
Press("PADDUP")
Press("PAD1")
Check(page.daily and not page.routeMap, "the Chapter bookmark resumes the chapter with the controller")
Eq(page.piece, 4, "the controller bookmark preserves the chapter")
Check(focus:Focus("route-map", "left"), "Map is still reachable from the chapter")
Press("PAD1")
Press("PAD2")
Eq(page.piece, 4, "controller Back preserves the chapter")
Eq(focus:Current().key, "route-map", "controller Back restores the Day map link")
Eq(focus:Current().group, "left", "controller Back returns to the bookmark group")
Press("PAD1")
Check(focus:Focus("route-scope", "left"), "the map scope is controller-reachable")
Press("PAD1")
Check(page.routeMap.chapterOnly, "A selects the current chapter")
Press("PAD1")
Check(not page.routeMap.chapterOnly, "A selects the whole day")
Press("PAD2")
Eq(focus:Current().key, "route-map", "controller Back restores the Day map link")
Press("PAD1")
Check(focus:Focus("reading-order", "left"), "Level stays controller-reachable on the map")
Press("PAD1")
Check(not page.daily and not page.routeMap, "the Level bookmark opens level reading from the map")
page.routeLink:Click()
page.order:Click()
Check(page.daily and not page.routeMap, "Chapter switches from the level map to chronological reading")

Section("an overnight account opens from either date with maps limited to the chosen passage")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
local midnight = os.time({ year = 2026, month = 11, day = 22, hour = 0 })
local overnight = midnight - 600
mock.now = midnight + 2 * 3600
local function LongStop(at, mapID, name)
    Stop(at, mapID, name)
    local seg = j.segments[#j.segments]
    seg.to, seg.seconds = at + 600, 600
end
LongStop(overnight, home, "Red Rocks")
LongStop(midnight, away, "The Crossroads")
local sittings = ns.Sittings.List(j)
sittings[#sittings + 1] = { from = overnight, to = midnight + 600 }
j.sittings = ns.Sittings.Lines(sittings)
j.finales[#j.finales + 1] = { t = midnight + 5, title = "The Second Crossing", mapID = away, level = 10 }
local guid = F.FRIEND.guid
ns.Characters.Observe(guid, { first = "Bram", surname = "Redfen" })
ns.Diary.Add(guid, { source = "test" })
ns.db.sessions[1] = { id = 1, me = F.SELF.guid, startedAt = midnight + 40, endedAt = midnight + 350,
    kind = "party", zones = {}, deaths = {}, participants = {
        [guid] = { since = midnight + 40, last = midnight + 350, seconds = 310 },
    } }
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(overnight), "the starting time opens the overnight account")
local openingDate = Day().day
page.dayHistory:Click()
Check(SelectArchiveDay("day:" .. openingDate), "the calendar includes the opening date")
local openingExcerpt = page.archive.details.excerpt
Check(SelectArchiveDay("day:" .. midnight), "the calendar includes the continuation's date")
Check(openingExcerpt and page.archive.details.excerpt == openingExcerpt,
    "a civil midnight link previews the same diary date as the opening sitting")
page.archive.continue:Click()
Eq(Day().day, openingDate, "the other date opens the same account")
Eq(Day().outings[page.piece].from, overnight, "the continuation opens the recorded outing")
mock.pad.ui = true
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
local phaseLink = "passage-route:" .. midnight
Check(not Find(phaseLink), "the story has no repeated passage map links")
Check(focus:Focus("route-map", "left"), "open the day map from the chapter")
Press("PAD1")
Check(focus:Focus(phaseLink, "left"), "the individual passage map is controller-reachable")
Press("PAD1")
Eq(#page.routeMap.visits, 1, "the passage excludes the earlier map")
Eq(page.routeMap.visits[1].mapID, away, "only observations from this passage appear")
Press("PAD2")
Eq(focus:Current().key, phaseLink, "Back restores the passage-map focus")
Press("PAD2")
Eq(focus:Current().key, "route-map", "another Back returns to the same chapter")
local personKey = "chapter-person:" .. guid
Check(focus:Focus("outing-details", "left"), "the details disclosure is controller-reachable")
Press("PAD1")
Eq(focus:Current().key, "outing-details", "opening details keeps focus on their disclosure")
Check(focus:Focus(personKey, "left"), "the named related person has a controller-reachable link")
Press("PAD1")
Check(ns.UI.JournalView() == "people" and ns.UI.JournalFrame().outingBack:IsShown(),
    "the person opens with an explicit return to the chapter")
Press("PAD2")
Eq(ns.UI.JournalView(), "journey", "Back from the person returns to the reader")
Eq(focus:Current().key, personKey, "Back returns to the exact related person link")

Section("new observations wait for refresh and refresh restores a long paragraph")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
local heightOf = page.measure.GetStringHeight
page.measure.GetStringHeight = function(self)
    if self:GetText():find("The Second Crossing", 1, true) then
        return select(2, self:GetFont()) == 20 and 760 or 620
    end
    return heightOf(self)
end
Diary.Rebuild(true)
local function SecondCrossing()
    for i, item in ipairs(page.items) do
        if item.readBlock and item.text:find("The Second Crossing", 1, true) then return item, i end
    end
end
local previous, secondAt = SecondCrossing()
Check(previous and previous.height > page.entries.smooth, "the fixture wraps beyond one page")
page.entries:SetOffset(secondAt - 1)
page.entries:SetPosition(page.entries.pos + 97)
Eq(page.entries.rows[1].item, previous, "a long paragraph remains readable while clipped")
local pos = page.entries.pos
local standardHeight = previous.height
ns.SetSetting("largeStoryText", true)
local enlarged = SecondCrossing()
Check(enlarged.height > standardHeight, "larger story text reused the old paragraph bounds")
Eq(select(2, page.entries.rows[1].text:GetFont()), 20, "the visible paragraph did not take the larger font")
Eq(page.entries.rows[1].item, enlarged, "reflow moved away from the open paragraph")
Check(math.abs(page.entries.pos - (pos - 97 + 97 * enlarged.height / standardHeight)) < 1,
    "reflow follows the same relative position within the open paragraph")
ns.SetSetting("largeStoryText", false)
previous, secondAt = SecondCrossing()
Eq(select(2, page.entries.rows[1].text:GetFont()), 18, "switching back did not restore the standard font")
Check(math.abs(page.entries.pos - pos) < 1, "switching back preserves the original relative position")

local itemGUID = "Item-1-0-987"
ns.Workmanship.Add(j, { t = overnight + 30, level = 10, kind = "craft", itemID = 2580, itemGUID = itemGUID,
    name = "Road Cloak", link = ns.TestData.Link(3, 2580, "Road Cloak"), quantity = 1 },
    { mapID = home, subZone = "Red Rocks" })
ns.Workmanship.Wear(j, itemGUID, 10, overnight + 60)
J.Touch()
page.parent:GetScript("OnUpdate")(page.parent, 1.1)
Check(page.refreshLink:IsShown(), "new observations offer explicit refresh")
local refresh = page.refreshLink
local refreshRight, refreshTop, refreshPoint = Anchor(refresh)
local entriesRight, entriesTop = Anchor(page.dayHistory)
Check(refreshPoint == "TOPRIGHT" and refreshRight == entriesRight and refreshTop > entriesTop + page.dayHistory:GetHeight(),
    "refresh is right-aligned below Entries on the parchment")
Check(refreshTop + refresh:GetHeight() < Top(page.entries), "refresh clears the story")
local nameRight = page.name.recorded.points[1].args[1] + page.name:GetWidth()
Check(refreshRight - refresh:GetWidth() > nameRight, "refresh clears the name column even for a wrapped heading")
Eq(page.entries.pos, pos, "new capture does not move the current page")
Eq(page.entries.rows[1].item, previous, "the paragraph stays readable until refresh")
page.refreshLink:Click()
local current, nowAt = SecondCrossing()
local _, itemLink = Find("passage-item:" .. overnight)
Check(itemLink and itemLink > nowAt, "related item reading follows the chapter prose")
Eq(page.entries.rows[1].item, current, "refresh restores the same prose block after a story changes")
local posBeforeOffset = page.entries.pos
page.entries:SetOffset(nowAt - 1)
Check(math.abs(posBeforeOffset - (page.entries.pos + 97)) < 1, "refresh restores the within-paragraph position")
page.entries:SetPosition(posBeforeOffset)
Check(not page.refreshLink:IsShown(), "the refresh action is consumed")
pos = page.entries.pos
ns.UI.CloseJournal()
ns.InitDB()
ns.UI.ShowJournal()
Eq(page.entries.rows[1].item.readKey, current.readKey, "reopening restores the same prose block")
local reopenedPos = page.entries.pos
page.entries:SetOffset(page.entries.offset)
Eq(reopenedPos - page.entries.pos, 97, "the same offset within the block survives after the temporary Back row is gone")
page.entries:SetPosition(reopenedPos)

mock.pad.ui = true
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
Check(focus:Focus(current.readKey, "left"), "the controller can reach a passive paragraph")
local readingPos = page.entries.pos
Press("PADDDOWN")
Check(page.entries.pos > readingPos, "down scrolls through a paragraph taller than the page")
Eq(focus:Current().key, current.readKey, "reading further keeps the same paragraph in focus")
Press("PADDUP")
Check(page.entries.pos <= readingPos, "up scrolls back through the paragraph")
page.measure.GetStringHeight = heightOf
J.Touch()
page.parent:GetScript("OnUpdate")(page.parent, 1.1)
Check(focus:Focus("day-history", "left"), "Entries is reachable")
Press("PADDDOWN")
Eq(focus:Current().key, "refresh-page", "the controller reaches refresh below Entries")
Press("PAD1")
Check(not page.refreshLink:IsShown(), "the controller refreshes the page")

Section("durable reading destinations survive calendar changes and reject an erased outing")
mock.pad.ui = false
mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
local Days, Sittings = ns.JourneyDays, ns.Sittings
local persisted = Sittings.List(j)
for _, sitting in ipairs(persisted) do
    sitting.id = sitting.id or J.NewID(j)
    sitting.entryID = sitting.entryID or J.NewID(j)
end
j.sittings = Sittings.Lines(persisted)
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(overnight), "open the persisted outing before following a link")
local function CurrentRef() return Days.OutingRef(Day().outings[page.piece]) end
local originalDay, ref = Day().day, CurrentRef()
Check(ref, "the reading origin has a persisted outing ID")
local source = Diary.OutingDestination(overnight, true)
Check(source.passageRef, "the navigation destination also identifies the first passage by ID")
Check(Diary.FollowOutingLink(function() return Diary.OpenOutingAt(fourth) end), "follow the next related page")
local originalDate = date
date = function(format, at)
    return originalDate(format, at and at + 6 * 3600 or nil)
end
J.Touch()
ns.UI.RefreshJourneyPage(false)
local shifted = Diary.OutingByRef(ref)
Check(shifted and shifted.day ~= originalDay, "the same outing projects onto another civil date")
Eq(Diary.OutingDestination(overnight, true).passageRef, source.passageRef, "the passage ID is independent of its civil heading")
Check(Diary.ReturnToOuting(), "follow Back after the civil label changes")
Eq(CurrentRef(), ref, "Back returns the same outing rather than the old calendar row")
Eq(Day().day, shifted.day, "the restored outing is displayed on its current date")
ns.UI.CloseJournal()
ns.InitDB()
ns.UI.ShowJournal(nil, "journey")
Eq(CurrentRef(), ref, "the primary bookmark resolves the persisted outing after reopening")

local replacementRow
for _, item in ipairs(page.items) do
    if item.readAt then replacementRow = item; break end
end
Check(replacementRow, "the remaining chapter contains timed reading rows")
ns.UI.CloseJournal()
local book = ns.DayReading().books[ns.diaryShared and "shared" or "separate"]
book.position.passageRef = ("p:%.0f"):format(ns.NewJourneyID())
book.position.key, book.position.blockAt = replacementRow.readKey or replacementRow.chapterKey, replacementRow.readAt
ns.UI.ShowJournal(nil, "journey")
Eq(CurrentRef(), ref, "a missing passage keeps the surviving chapter open")
Eq(page.entries.offset, page.rubrics[page.open] - 1, "a missing passage starts at the chapter heading")

local liveSource = Diary.OutingDestination(overnight)
Check(not Diary.OpenOutingDestination(source), "a pre-reload volatile action cannot cross its original store lifetime")
Check(Diary.OpenOutingDestination(liveSource), "a fresh destination resolves the same durable outing")
for i = 1, 18 do
    local nextOuting = i % 2 == 1 and fourth or overnight
    Check(Diary.FollowOutingLink(function() return Diary.OpenOutingAt(nextOuting) end), "follow a further outgoing link")
end
Eq(#page.outingTrail, 16, "the Back path is bounded")
Eq(page.outingTrail[1].outingRef, ref, "bounded Back history retains the invoking root")
while page.outingTrail do Check(Diary.ReturnToOuting(), "unwind a retained destination") end
Eq(CurrentRef(), ref, "unwinding returns to the original outing")

Check(Diary.FollowOutingLink(function() return Diary.OpenOutingAt(fourth) end), "follow away before the original is erased")
persisted = Sittings.List(j)
for _, sitting in ipairs(persisted) do
    if sitting.from == overnight then sitting.entryID = J.NewID(j); break end
end
j.sittings = Sittings.Lines(persisted)
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(not Diary.OutingByRef(ref), "the erased outing ID no longer resolves")
Check(not Diary.OpenOutingDestination(liveSource), "the old destination does not attach to the same-time replacement")
Check(Diary.ReturnToOuting(), "Back handles the missing source")
Check(page.readHistory and page.piece == 0, "the reader returns to the date index instead of the replacement outing")
date = originalDate

Section("legacy reading positions cannot cross a whole diary wipe")
ns.UI.CloseJournal()
book = ns.DayReading().books[ns.diaryShared and "shared" or "separate"]
book.position = { day = originalDay, at = overnight }
book.chapters = { [originalDay] = overnight }
book.chapterRefs = nil
ns.WipeData()
ns.InitDB()
Eq(next(Diary.DateBookmarks()), nil, "old timestamp-only chapter bookmarks stay cleared after reload")
