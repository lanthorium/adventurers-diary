local T = ...
local mock, Eq, Check = T.mock, T.Eq, T.Check
local ns = T.Boot()
local Diary, Journey = ns.UI.YourDiary, ns.Journey
local start = ns.DayStart(mock.now) + 9 * 3600
local where = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks", x = 0.44, y = 0.54 }
mock.now = start + 180
local journey = Journey.Begin(ns.ownGUID, start, 10, where.mapID)
journey.segments = { { kind = "stop", from = start, to = start + 160, seconds = 160,
    mapID = where.mapID, subZone = where.subZone, x = where.x, y = where.y, r = 20,
    levelFrom = 10, levelTo = 10 } }
journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 160 } })
local rare = Journey.Append(journey, "worldMoments", { kind = "rare", name = "Ashwing", npcID = 97001,
    t = start + 80, subZone = where.subZone }, where)
Journey.Touch()

T.Section("a quiet sighting reaches the outing reader and native Copy once")
ns.UI.ShowJournal(nil, "journey")
Check(Diary.OpenOutingAt(start), "open the outing that contained the observation")
local page = ns.UI.JourneyPage()
local reading = Diary.EntryItems(page.recap, page.now, page.fights)
local line, count = "I spotted Ashwing.", 0
for _, item in ipairs(reading) do
    if item.readBlock and item.text == line then count = count + 1 end
end
Eq(count, 1, "the reader tells the sighting once")

local function Copy()
    local show = StaticPopup_Show
    local box = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, words) self.words = words end }
    StaticPopup_Show = function() return { EditBox = box } end
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    StaticPopup_Show = show
    return box.words
end
Eq(Copy():match("^.-\n\n(.*)$"), line, "native Copy uses the same account")

T.Section("the itinerary retains the observed point and opens the matching pin")
local function OpenPin(label)
    for _, item in ipairs(page.items) do
        if item.action and item.text:find(label, 1, true) then
            item.action()
            return page.routeMap.moment
        end
    end
end
local function PinTip(title)
    local plate = page.plates[1]
    for i = 1, plate.hover.used do
        local hover = plate.hover[i]
        hover.scripts.OnEnter(hover)
        if GameTooltip.text == title then
            local lines = GameTooltip.lines
            hover.scripts.OnLeave(hover)
            return lines
        end
        hover.scripts.OnLeave(hover)
    end
end
Check(Diary.ToggleRouteMap(), "open the outing map")
local chosen = OpenPin("Spotted Ashwing")
Eq(chosen and chosen.worldMoment, rare, "selecting the named moment selects its original map pin")
Eq(chosen.x, where.x, "the pin uses the character's saved position")
Eq(page.plates[1].counts.worldMoments, 1, "the selected map draws the world moment")
local tip = PinTip("Spotted Ashwing")
Eq(tip and tip[1][1], "At Red Rocks", "the drawn pin can be read with its recorded place")

T.Section("a marked moment and a duel retain their separate map meanings")
Check(Diary.ToggleRouteMap(), "return to the outing")
mock.position, mock.now = { x = 0.51, y = 0.57 }, start + 105
mock.SetUnit("target", { guid = "Creature-0-1-1-1-97002-0000000001", isPlayer = false,
    name = { "River Doe" }, classification = "normal" })
Check(ns.JournalMemories.MarkMoment(), "mark the moment near the doe")
mock.now = start + 180
local winner, loser = T.F.STRANGER.guid, T.F.FRIEND.guid
ns.Characters.Observe(winner, { first = "Alder", surname = "Moss" })
ns.Characters.Observe(loser, { first = "Mira", surname = "Reed" })
Journey.Append(journey, "worldMoments", { kind = "duelFled", t = start + 150, winnerGUID = winner, loserGUID = loser },
    { mapID = where.mapID, x = 0.53, y = 0.61 })
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
local annotated
for _, item in ipairs(page.items) do
    if item.text and item.text:find("Recently spotted River Doe", 1, true) then annotated = item end
end
Check(annotated, "the outing shows the recent creature next to the manual mark")
Check(Diary.ToggleRouteMap(), "open the map with the later moments")
local manual = OpenPin("A moment you marked")
Eq(manual and manual.x, 0.51, "the marked moment opens at the player's position")
tip = PinTip("A moment you marked")
Eq(tip and tip[1][1], "Recently spotted River Doe", "the pin shows context as a separate fact")
local mark = ns.JournalMemories.EncounterNotes(ns.ownGUID, start + 105, start + 106)[1]
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, mark, "It paused at the water."), "caption the marked moment")
ns.UI.RefreshJourneyPage(false)
local refreshed = page.routeMap.moment
Eq(refreshed and refreshed.worldMoment.kind, "marked", "editing a note retains the selected map pin")
local duel = OpenPin("Mira Reed fled a duel with Alder Moss")
Eq(duel and duel.worldMoment.kind, "duelFled", "the retreat says who fled without crediting the player")

T.Section("the map never borrows a location for a world moment")
local unplaced = Journey.Append(journey, "worldMoments", { kind = "rare", name = "Mistwing", npcID = 97003,
    t = start + 85 }, { mapID = 1413 })
Eq(unplaced.mapID, 1413, "the other zone was readable")
local moments = ns.JourneyRecap.Moments(journey, { from = start, to = start + 160, worldMoments = { unplaced } }, {})
local pin
for _, moment in ipairs(moments) do
    if moment.worldMoment == unplaced then pin = moment end
end
Eq(pin, nil, "a sighting with no coordinates has no pin in the other zone")

T.Section("the diary and map keep both observations as one encounter")
Check(Diary.ToggleRouteMap(), "leave the map before opening the next outing")
local nextDay = start + 86400
mock.now = nextDay
mock.position, mock.subZone = { x = 0.48, y = 0.53 }, "Red Rocks"
local beast = { guid = "Creature-0-1-1-1-97004-0000000001", isPlayer = false,
    name = { "Greyhorn" }, classification = "rare" }
local readDead = UnitIsDeadOrGhost
UnitIsDeadOrGhost = function(unit)
    if unit == "target" then return beast.dead == true end
    return readDead(unit)
end
mock.SetUnit("target", beast)
mock.fire("PLAYER_TARGET_CHANGED")
mock.now = nextDay + 180
mock.position = { x = 0.6, y = 0.59 }
mock.subZone = "Bloodhoof Village"
beast.dead = true
mock.fire("UNIT_FLAGS", "target")
UnitIsDeadOrGhost = readDead
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay), "open the quiet outing containing the first sample")
local early
for _, item in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
    if item.readBlock and item.text:find("Greyhorn", 1, true) then early = item.text end
end
Eq(early, "At Red Rocks, I spotted Greyhorn.", "the earlier reading names the player's place without borrowing a later outcome")
local sightingCopy = Copy()
Check(sightingCopy:find(early, 1, true) and not sightingCopy:find("found it dead", 1, true),
    "Copy keeps the sighting at the observed place and time: " .. sightingCopy)
journey.segments[#journey.segments + 1] = {
    kind = "stop", from = nextDay + 150, to = nextDay + 181, seconds = 31, mapID = where.mapID,
    subZone = mock.subZone, x = mock.position.x, y = mock.position.y, levelFrom = 10, levelTo = 10,
}
mock.now = nextDay + 181
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(nextDay), "open the outing when the road reaches both observations")
local developed = "I spotted Greyhorn at Red Rocks. Later I found it dead at Bloodhoof Village."
local timesTold, paragraphs = 0, {}
for _, item in ipairs(Diary.EntryItems(page.recap, page.now, page.fights)) do
    if item.readBlock then
        paragraphs[#paragraphs + 1] = item.text
        if item.text == developed then timesTold = timesTold + 1 end
    end
end
Eq(timesTold, 1, "the reader tells the developing encounter once: " .. table.concat(paragraphs, " / "))
Check(Diary.ToggleRouteMap(), "show the developed encounter on the map")
local original = OpenPin("Spotted Greyhorn")
Eq(original and original.x, 0.48, "the map still shows the original observation")
Eq(page.plates[1].counts.worldMoments, 1, "the later sample does not produce a second pin")
tip = PinTip("Spotted Greyhorn")
Eq(tip and tip[1][1], "At Red Rocks", "the pin names the living sighting at its original place")
