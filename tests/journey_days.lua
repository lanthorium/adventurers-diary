local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local J, Days, Diary = ns.Journey, ns.JourneyDays, ns.UI.YourDiary
local me, ally = F.SELF.guid, F.FRIEND.guid
local H, DAY = 3600, T.DAY
local home, other = 1412, 1413
local morning = os.time({ year = 2026, month = 11, day = 10, hour = 9 })
local night = morning + DAY + 14 * H
local nextEvening = morning + 2 * DAY + 8 * H
local latest = morning + 3 * DAY
mock.now = latest + 3 * H
mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))

local j = J.Begin(me, morning, 10, home)
local function Stop(from, to, map, zone, level)
    local seg = { kind = "stop", from = from, to = to, seconds = to - from, levelFrom = level, levelTo = level,
        mapID = map, x = 0.5, y = 0.5, subZone = zone, r = 20, act = { combat = 100 } }
    j.segments[#j.segments + 1] = seg
end
Stop(morning, morning + H, home, "Red Rocks", 10)
Stop(night, night + 2 * H, home, "Bloodhoof Village", 10)
Stop(night + 4 * H, night + 8 * H, other, "The Crossroads", 11)
Stop(nextEvening, nextEvening + H, other, "Ratchet", 11)
Stop(latest, latest + H, home, "Camp Narache", 12)
j.sittings = ns.Sittings.Lines({
    { from = morning, to = morning + H }, { from = night, to = night + 8 * H },
    { from = nextEvening, to = nextEvening + H }, { from = latest, to = latest + H },
})
j.levels[11] = { at = night + 4 * H, mapID = other, x = 0.5, y = 0.5 }
j.levels[12] = { at = latest, mapID = home, x = 0.5, y = 0.5 }
j.finales = {
    { t = night + 4 * H, mapID = other, title = "One Last Walk", n = 2, level = 11 },
    { t = nextEvening + 20, mapID = home, title = "Hidden Visit", n = 2, level = 11, custom = { hidden = true } },
}
ns.Characters.Observe(ally, { first = "Bram", surname = "Redfen", faction = "Horde" })
ns.Diary.Add(ally, { source = "test" })
ns.db.sessions[1] = { id = 1, me = me, startedAt = night, endedAt = night + 8 * H, zones = { "Mulgore" }, participants = {
    [ally] = { since = night, last = night + H, seconds = H, levelStart = 10 },
} }
ns.db.instances[1] = { id = 1, me = me, name = "Wailing Caverns", instanceID = 43,
    startedAt = night + 300, endedAt = night + 900, spans = { { from = night + 300, to = night + 900 } }, bossesKilled = {} }
J.Touch()

Section("a continuous outing and both levels belong to the date it began")
local recap, ctx = ns.JourneyRecap.For(me)
local index = Days.Build(j, ctx, recap)
Eq(#index.entries, 4, "the overnight visit is neither duplicated nor discarded")
local second = index.entries[2]
Eq(Days.DateOf(index, night + 7 * H), second.day, "a sitting stays on its opening date after dawn")
Eq(Days.DateOf(index, latest - 6 * H), index.entries[3].day, "a new sitting before five has the previous date")
Days.Prepare(index, second, j, ctx)
Eq(#second.pieces, 1, "crossing a level kept a single chronological passage")
Eq(#second.pieces[1].finales, 1, "a finale is shown once across the level boundary")
Eq(#second.pieces[1].places, 2, "both sides of the boundary have maps")
Eq(second.pieces[1].people[1].guid, ally, "the known companion belongs to the outing")
Eq(second.pieces[1].people[1].seconds, H, "only the time actually shared is credited")
Eq(#second.pieces[1].attempts, 1, "a kept dungeon visit without a boss still appears")
Eq(#second.pieces[1].runs, 0, "surfacing the visit did not invent a boss kill")

Section("companion time follows only the relevant stretches of an outing")
do
    local departed, together, returning, remote, totals = "Aster", "Bram", "Cora", "Dane", "Eve"
    local start = 100000
    local function Span(a, b) return { start + a, start + b } end
    local different = { sessions = { {
        startedAt = start, endedAt = start + 3 * H, source = "group", participants = {
            [departed] = { since = start, last = start + H / 2, seconds = H / 2 },
            [together] = { since = start, last = start + 3 * H, seconds = 3 * H, near = { Span(0, 3 * H) } },
            [returning] = { since = start, last = start + 3 * H, seconds = 3 * H,
                near = { Span(0, H / 2), Span(2 * H + 600, 2 * H + 1200) } },
            [remote] = { since = start, last = start + 3 * H - 30, seconds = 3 * H - 30, near = {} },
            [totals] = { seconds = H / 2 },
        },
    } } }
    local function During(from, to)
        local scope = ns.JourneyRecap.Gather({ segments = {} }, start + from, start + to, different)
        local result = {}
        for _, person in ipairs(scope.people) do result[person.guid] = person end
        return result
    end
    local last = During(2 * H, 3 * H)
    Eq(last[departed], nil, "a participant who left early is absent")
    Eq(last[together].seconds, H, "a stretch spanning both edges contributes")
    Eq(last[returning].seconds, 600, "only the post-return stretch contributes")
    Check(last[remote].grouped and not last[remote].company, "a remote group member was not seen together")
    Eq(last[totals], nil, "an old total is not distributed across later passages")
    Eq(During(H, 2 * H)[returning], nil, "the gap between visits is not narrated as company")
    Eq(During(H, 2 * H)[remote], nil, "a remote roster total does not show coverage between its endpoints")
end

Section("an earlier place needs retained evidence from the player's journey")
Eq(Days.Previous(index, home, index.entries[4].day), second, "a hidden event does not create a newer visit")
Eq(Days.Previous(index, other, second.day), nil, "a different zone's day cannot be substituted")
Eq(Days.Previous(index, home, second.day), index.entries[1], "quiet recorded travel is enough")

Section("retained item cards and inserted memories have dates without a recorded road")
Check(not Days.HasCards({ firsts = { shoulder = false } }), "gear already owned did not create a card")
local quiet = {
    firsts = { shoulder = false, uncommon = { t = morning, mapID = home, x = 0.5, y = 0.5, name = "Alder Wand" } },
    upgrades = { { t = night, mapID = other, x = 0.5, y = 0.5, name = "Copper Buckler" } },
    custom = { { t = nextEvening, kind = "find", what = "bag", mapID = home, x = 0.5, y = 0.5,
        name = "Linen Bag" } },
}
Check(Days.HasCards(quiet), "a journey with only retained cards is still readable")
local quietIndex = Days.Build(quiet, { now = ctx.now, me = me }, recap)
Eq(#quietIndex.entries, 3, "first, upgrade and inserted card each supply a date")
Eq(Days.Previous(quietIndex, home, index.entries[4].day), quietIndex.entries[3], "the inserted card is place evidence")
local cardDay = Days.Prepare(quietIndex, quietIndex.entries[3], quiet, { now = ctx.now, me = me })
Eq(cardDay.pieces[1].finds[1].rec.name, "Linen Bag", "the day still includes the card at the end of the range")

Section("an outing passage and the previous place can be opened from the book")
ns.UI.ShowJournal()
ns.UI.RefreshJourneyPage()
local page = ns.UI.JourneyPage()
page.order:Click()
Check(page.daily, "the reading link changed to dates")
Eq(page.piece, 1, "reading by date opens the first chapter of an unread day")
Diary.OpenLevel(2)
local passage
for _, item in ipairs(page.items) do if item.passage then passage = item; break end end
Check(passage and passage.text:find("I visited Wailing Caverns.", 1, true), "the overview tells the unfinished outing")
Check(Diary.OpenItem(passage), "the passage works even without a mapped dungeon")
Eq(page.piece, 1, "the passage selected the original outing")
Check(type(page.layout) == "number", "the outing's facing maps were rendered")

Diary.OpenLevel(4)
Diary.OpenFull(home)
local plate = page.plates[1]
plate:ZoomAt(1)
local zoom = plate.look.goal.f
local earlier
for _, item in ipairs(page.items) do if item.placeLink then earlier = item; break end end
Check(earlier and earlier.text:find("See this place on", 1, true), "a dated link appears beside the map")
Check(not earlier.text:find("\n", 1, true), "a quiet visit stays brief even if the outing had events in another zone")
-- Clicking an existing link must survive a data refresh that redraws the
-- source map before looking for the earlier visit again.
J.Touch()
Check(Diary.OpenItem(earlier), "the earlier page opens")
Eq(page.recap.entries[page.open].day, second.day, "the earlier date is the latest separate visit")
Eq(page.mode, "full", "the previous story opens beside the same map")
Check(not page.foot.meta:IsShown(), "the foot does not report all-time company on a dated map")
Diary.FullBack()
Eq(page.open, 4, "map Back restores the later date")
Eq(page.mode, "full", "map Back restores the map, not its overview")
Eq(page.plates[1].look.goal.f, zoom, "map Back restores the pending zoom")

Section("the controller can step from the map to the dated link")
local Pad = ns.UI.Pad
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
Pad.Opened(ns.UI.JournalFrame())
Pad.Refresh()
local scope = Pad.Scope("yourdiary")
local catcher = Pad.Catcher(ns.UI.JournalFrame())
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
scope.focus:EnterGroup("full")
for _ = 1, 15 do
    if scope.focus:Current().group == "left" then break end
    Press("PADDLEFT")
end
Eq(scope.focus:Current().group, "left", "the left edge reaches the contents")
Check(scope.focus:Focus("place-link", "left"), "the dated link is reachable as a row")
Press("PAD1")
Eq(page.open, 2, "A follows the link without zooming the map")
Press("PAD2")
Eq(page.open, 4, "B returns to the original date")
Eq(scope.focus:Current().key, "place-link", "the pad returns to the original link")

Section("removing the evidence returns the reader to the original map")
Diary.FollowEarlierPlace()
Eq(page.open, 2, "setup: the earlier date is open")
j.segments[2].mapID = other
J.Touch()
ns.UI.RefreshJourneyPage(false)
Eq(page.open, 4, "an earlier page lost its only evidence of this place")
Eq(page.mode, "full", "the original map is restored after the removal")
Eq(page.plates[1].look.goal.f, zoom, "the zoom is restored after the removal")

Section("a passage opens the same outing's map and returns to its row")
local later = morning + 5 * H
Stop(later, later + H, home, "Darkwater Bluff", 10)
local stop = table.remove(j.segments)
stop.x = 0.91
table.insert(j.segments, 2, stop)
local sittings = ns.Sittings.List(j)
table.insert(sittings, 2, { from = later, to = later + H })
j.sittings = ns.Sittings.Lines(sittings)
J.Touch()
ns.UI.RefreshJourneyPage(false)
Diary.OpenLevel(1)
local quietPassage
for _, item in ipairs(page.items) do if item.passage then quietPassage = item; break end end
Check(quietPassage and quietPassage.text:find("Red Rocks", 1, true), "the quiet outing names its recorded stop")
Check(Diary.OpenItem(quietPassage), "the passage opens from the overview")
Eq(page.mode, "full", "a located passage opens a full map")
Eq(page.fullMap, home, "the map matches the passage")
Eq(page.piece, 1, "the map belongs to the passage's outing")
for _, item in ipairs(page.items) do
    Check(not (item.text and item.text:find("Darkwater Bluff", 1, true)), "the map's prose stays in the chosen outing")
end
Check(math.abs(page.plates[1].look.c0[1] - 0.5) < 0.01, "the map centres on the chosen stop")
page.plates[1]:ZoomAt(1)
local passageZoom = page.plates[1].look.goal.f
J.Touch()
ns.UI.RefreshJourneyPage(false)
Eq(page.plates[1].look.goal.f, passageZoom, "refreshing the same passage map keeps its zoom")
Diary.FullBack()
Eq(page.piece, 0, "Back returns to the date overview")
Check(scope.focus:Focus("passage:1", "left"), "the controller can reach the passage")
Press("PAD1")
Eq(page.fullMap, home, "A opens the same map as clicking")
Press("PAD2")
Eq(page.piece, 0, "B returns to the date overview")
Eq(scope.focus:Current().key, "passage:1", "B restores the original passage's focus")

mock.mapArt[home] = nil
Check(Diary.OpenItem(quietPassage), "the passage still works when the game has no map art")
Eq(page.mode, "plates", "an unavailable map falls back to the outing view")
Eq(page.piece, 1, "the fallback keeps the correct outing")

Section("hiding a passage's lead closes its out-of-date map")
mock.mapArt[home] = true
local lead = { t = morning + 60, mapID = other, x = 0.5, y = 0.5, title = "A Way Through", n = 2, level = 10 }
table.insert(j.finales, 1, lead)
J.Touch()
ns.UI.RefreshJourneyPage(false)
Diary.OpenLevel(1)
local byQuest
for _, item in ipairs(page.items) do if item.passage == 1 then byQuest = item; break end end
Check(byQuest and Diary.OpenItem(byQuest), "the selected quest's passage opens")
Eq(page.fullMap, other, "the passage initially shows its quest's map")
lead.custom = { hidden = true }
J.Touch()
ns.UI.RefreshJourneyPage(false)
Eq(page.mode, "plates", "a different lead does not send the reader to a new map")
Eq(page.piece, 1, "the still-valid outing is kept")
Eq(page.fullMap, nil, "the out-of-date map is no longer open")

Section("earlier visits recall the right fact and open its own outing")
local bluff = night - 6 * H
Stop(bluff, bluff + H, home, "Darkwater Bluff", 10)
table.insert(j.segments, 3, table.remove(j.segments))
local bluffStop, villageStop = j.segments[3], j.segments[4]
bluffStop.x = 0.91
villageStop.mapID, villageStop.x = home, 0.10
j.segments[#j.segments].subZone = "Darkwater Bluff"
sittings = ns.Sittings.List(j)
table.insert(sittings, 3, { from = bluff, to = bluff + H })
j.sittings = ns.Sittings.Lines(sittings)
j.levels[10] = { at = bluff + 30, mapID = home, x = 0.91, y = 0.5, subZone = "Darkwater Bluff" }
local finale = { t = night + 60, mapID = home, x = 0.10, y = 0.5, title = "The Village's Thanks", n = 2, level = 10 }
table.insert(j.finales, 2, finale)
J.Touch()
ns.UI.RefreshJourneyPage(false)

local function ReadItem(field)
    for i, item in ipairs(page.items) do if item[field] then return item, i end end
end

Diary.OpenLevel(4)
Diary.OpenFull(home)
local byZone, rowIndex = ReadItem("placeLink")
Check(byZone.text:find("The Village's Thanks", 1, true), "the zone link recalls its latest outing's quest")
Check(not byZone.text:find("I reached level", 1, true), "it leaves out the level reached in a different outing that date")
page.entries:Reveal(rowIndex)
local row = page.entries:RowOf(rowIndex)
Check(row and row.text:GetText() == byZone.text and row.actionLine:IsShown(), "the dated reason is rendered as a link")
row:Click()
Eq(page.piece, 2, "the zone map opens in the latest matching outing")
Check(page.plates[1].look.c0[1] < 0.5, "the map centres on the selected outing instead of the whole date")
Diary.FullBack()

Diary.OpenLevel(4)
Check(Diary.OpenItem(ReadItem("passage")), "open the story whose lead names the bluff")
local byName = ReadItem("placeLink")
Check(byName.text:find("I reached level 10 at Darkwater Bluff.", 1, true), "the named place recalls its recorded milestone")
Check(not byName.text:find("The Village's Thanks", 1, true), "a different spot in the same zone cannot supply the fact")
Check(scope.focus:Focus("place-link", "left"), "the controller can select the link to the bluff")
Press("PAD1")
Eq(page.open, 2, "the earlier named visit remains grouped under its date")
Eq(page.piece, 1, "the named place takes precedence over a more recent same-zone outing")
Eq(page.fullMap, home, "the link opens the map containing the bluff")
Check(page.plates[1].look.c0[1] > 0.5, "the earlier map centres on the bluff outing")
page.plates[1]:ZoomAt(1)
local visitZoom = page.plates[1].look.goal.f
J.Touch()
ns.UI.RefreshJourneyPage(false)
Eq(page.piece, 1, "a normal refresh keeps the matched outing")
Eq(page.plates[1].look.goal.f, visitZoom, "the earlier outing's zoom survives a normal refresh")
Press("PAD2")
Eq(page.open, 4, "Back returns to the original bluff passage")
Eq(scope.focus:Current().key, "place-link", "Back restores focus to the link with the remembered reason")
Press("PAD1")

stop.subZone, bluffStop.subZone, j.levels[10].subZone = nil, nil, nil
J.Touch()
ns.UI.RefreshJourneyPage(false)
Eq(page.open, 4, "losing the named evidence returns to the original passage")
Check(page.passageMap, "the original passage's scope is restored")
local lessPrecise = ReadItem("placeLink")
Check(lessPrecise.text:find("See Mulgore on", 1, true), "a zone-only fallback names the zone instead of claiming the same spot")
Check(lessPrecise.text:find("The Village's Thanks", 1, true), "the fallback recalls a fact from its own destination")

Section("a run or battleground resumes normal navigation from an earlier map")
bluffStop.subZone = "Darkwater Bluff"
ns.db.instances[1].bossesKilled = { "Kresh" }
local function KeepMatch(startedAt)
    ns.Matches.New({ map = 529, mapName = "Arathi Basin", level = 10, startedAt = startedAt,
        endedAt = startedAt + 120, state = "noboard", faction = 0, winner = 0 })
end

local function ReadOtherOuting(field, mode)
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    Diary.OpenLevel(4)
    Diary.OpenItem(ReadItem("passage"))
    Diary.OpenItem(ReadItem("placeLink"))
    Eq(page.piece, 1, "the earlier map is open at the first outing")
    Check(Diary.OpenItem(ReadItem(field)), "the next outing's page is reachable from its row")
    Eq(page.mode, mode, "the right page opens the chosen activity")
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    Eq(page.mode, mode, "a diary refresh keeps the activity open")
    Eq(page.piece, 2, "the diary stays in the outing that contains the activity")
end

KeepMatch(night + 1000)
ReadOtherOuting("run", "run")
ReadOtherOuting("bg", "match")
KeepMatch(night + 1200)
KeepMatch(night + 1400)
ReadOtherOuting("bg", "matches")

Section("a proven piece of gear connects the outings where it arrived and went on")
do
    local Upgrades = ns.Upgrades
    local function Gear(id, name, fields)
        local link = ns.TestData.Link(3, id, name)
        fields.link, fields.key, fields.level, fields.quality, fields.slot = link, Upgrades.Key(link), 11, 3, 5
        fields.was = { link = ns.TestData.Link(2, 10020, "Old Tunic"), ilvl = 3 }
        return J.Append(j, "upgrades", fields, { mapID = other, x = 0.5, y = 0.5 })
    end
    local gear = Gear(10021, "Wildtrail Vest", { found = morning + 80, t = nextEvening + 100, soloOrigin = true,
        itemGUID = "Item-0-000000100021" })
    local legacy = Gear(10022, "Early Traveller Vest", { found = gear.found, t = gear.t + 1 })
    local sameOuting = Gear(10023, "Quickchange Vest", { found = nextEvening + 20, t = gear.t + 2, soloOrigin = true })
    local missing = Gear(10024, "Unplaced Vest", { found = morning - 20, t = gear.t + 3, soloOrigin = true })
    ns.Firsts.Held(j, { shoulder = true })
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    local Story = Upgrades.Story
    local earlierDay, wearDay = Diary.OutingAt(gear.found), Diary.OutingAt(gear.t)
    Check(earlierDay and wearDay and earlierDay ~= wearDay, "the retained dates contain both times")
    Check(Story.Has(gear), "the gear supports an item story")
    Eq(j.firsts.shoulder, false, "opening the item story did not change already owned gear")
    Check(Story.Has(legacy), "a legacy item can tell its first-wear story")
    Eq(Story.OutingOrigin(legacy), nil, "a legacy key and timestamp do not prove an acquisition-to-wear link")
    Eq(Story.OutingOrigin(sameOuting), nil, "one outing needs no cross-reference")
    Eq(Story.OutingOrigin(missing), nil, "a time without a retained outing is not linked")
    Diary.OpenLevel(wearDay.index)
    local wearLink = ReadItem("outingLink")
    Eq(wearLink.text, "See when Wildtrail Vest reached your bags", "the wear outing links to acquisition")
    Check(Diary.OpenItem(wearLink), "the link is clickable")
    Eq(page.recap.entries[page.open], earlierDay, "the link opens the acquisition date")
    Eq(page.piece, 1, "the link opens the exact acquisition outing")
    local foundLink = ReadItem("outingLink")
    Eq(foundLink.text, "See when you wore Wildtrail Vest", "the acquisition points back to first wear")
    Eq(scope.focus:Current().key, foundLink.outingLink, "focus lands on the linked gear at the destination")
    Press("PAD1")
    Eq(page.recap.entries[page.open], wearDay, "the controller opens the wear outing from the reverse link")
    Eq(scope.focus:Current().key, wearLink.outingLink, "the reverse link restores focus to the gear")

    local card = Upgrades.Card.New(page.right)
    card:SetUpgrade({ m = { kind = "upgrade", t = gear.t, upgrade = gear }, rec = gear, mark = { 0, 0 } }, "solo", mock.now)
    card:Layout(40, 80, 176)
    Check(card.foot and card.foot:IsShown(), "the ordinary equipment card links to its story")
    card.foot:Click()
    local view = Story.View()
    Eq(view.title:GetText(), "Wildtrail Vest", "the story uses the item name")
    Check(view.prose[1]:GetText():find("in your bags", 1, true), "the story gives the observed acquisition without guessing a source")
    Check(view.prose[2]:GetText():find("first wore", 1, true), "the first wear is a separate event")
    Check(view.history:IsShown() and not view.trade:IsShown(), "the tracked copy offers related pages")
    Press("PAD2")
    Check(not view:IsShown(), "the controller can put the story away")
    Eq(scope.focus:Current().key, wearLink.outingLink, "putting it away restores the previous reading position")
    card.foot:Click()
    Check(Pad.Top().focus:Focus("history", "story"), "the controller can reach related pages")
    Press("PAD1")
    local history = Diary.MemoryHistory.View()
    Check(history and #history.rows.data == 2, "both exact item checkpoints use the common inset")
    Check(Pad.Top().focus:Focus("found", "pages"), "the controller can reach the earlier outing in the inset")
    Press("PAD1")
    Eq(page.recap.entries[page.open], earlierDay, "the sheet opens the earlier outing")
    Check(not view:IsShown(), "the sheet leaves the earlier outing readable")
    Story.Open({ gear })
    view.history:Click()
    Check(Pad.Top().focus:Focus("worn", "pages"), "the controller can reach the wear checkpoint")
    Press("PAD1")
    Eq(page.recap.entries[page.open], wearDay, "the sheet also opens the wear outing")
    card:Hide()

    local evening = latest + H + 900
    Stop(evening, evening + 900, home, "A nearby campsite", 12)
    local sittings = ns.Sittings.List(j)
    local extended = {}
    for i, sitting in ipairs(sittings) do extended[i] = sitting end
    extended[#extended + 1] = { from = evening, to = evening + 900 }
    j.sittings = ns.Sittings.Lines(extended)
    local later = Gear(10025, "Daybreak Vest", { found = latest + 50, t = evening + 20, soloOrigin = true })
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    local day, from = Diary.OutingAt(later.found)
    local secondDay, to = Diary.OutingAt(later.t)
    Check(day == secondDay and from ~= to, "same date can still have distinct outings")
    Diary.OpenLevel(day.index)
    ReadItem("outingLink").action()
    Eq(page.piece, to, "the same-day link opens the separate, later outing")
    later.custom = { link = ns.TestData.Link(3, 10025, "Mended Daybreak Vest") }
    J.Touch()
    ns.Fire("SD_DIARY_CHANGED")
    Check(ReadItem("outingLink").text:find("Mended Daybreak Vest", 1, true), "the link uses the visible item name")
    Story.Open({ later })
    Check(view.prose[1]:GetText():find(ns.UI.Format.Clock(later.found), 1, true), "same-day prose gives the acquisition time")
    Eq(view.title:GetText(), "Mended Daybreak Vest", "the sheet uses the visible item name")
    gear.custom = { hidden = true }
    later.custom = { hidden = true }
    J.Touch()
    ns.Fire("SD_DIARY_CHANGED")
    Check(not Story.Has(gear) and not Story.Has(later), "the links hide with the gear")
    Check(not ReadItem("outingLink"), "a hidden upgrade leaves no dated link")
    Check(not view:IsShown(), "hiding the gear also puts away its open story")
end

Section("a dated return links to the earlier recorded visit")
do
    local returned = latest + 21 * T.DAY
    mock.now = returned + H + 1
    Stop(returned, returned + H, home, "Darkwater Bluff", 12)
    local sittings = ns.Sittings.List(j)
    local extended = {}
    for i, sitting in ipairs(sittings) do extended[i] = sitting end
    extended[#extended + 1] = { from = returned, to = returned + H }
    j.sittings = ns.Sittings.Lines(extended)
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(returned + 1), "the return has its own dated account")
    local earlier = ReadItem("outingLink")
    Check(earlier and earlier.text:find("Last recorded at Darkwater Bluff on", 1, true),
        "the link describes a retained visit, without claiming where the character was in between")
    Check(Diary.OpenItem(earlier), "the previous-place link opens its saved reading destination")
    local previous = Diary.OutingAt(latest)
    Eq(page.recap.entries[page.open], previous, "the link takes you to the exact earlier date")
end

Section("a wide dated map lays its notes out under their recorded places")
do
    local from = mock.now + DAY
    mock.now = from + H
    local east = F.STRANGER.guid
    ns.Characters.Observe(east, { first = "Cora", faction = "Horde" })
    ns.Diary.Add(east, { source = "test" })
    local function Site(x, y, at, name, who)
        Stop(at, at + 240, home, name, 12)
        local seg = j.segments[#j.segments]
        seg.x, seg.y = x, y
        if who then
            ns.Sessions.New({ me = me, source = "group", startedAt = at, endedAt = at + 240,
                participants = { [who] = { since = at, last = at + 240, seconds = 240,
                    levelStart = 12, near = { { at, at + 240 } } } } })
        else
            ns.Campfire.Add(j, at + 90, { mapID = home, x = x, y = y, subZone = name })
        end
    end
    Site(0.65, 0.48, from, "Red Rocks", east)
    Site(0.49, 0.51, from + 600, "Bloodhoof Village", ally)
    Site(0.35, 0.54, from + 1200, "Camp Narache")
    local sittings = ns.Sittings.List(j)
    sittings[#sittings + 1] = { from = from, to = from + 1440 }
    j.sittings = ns.Sittings.Lines(sittings)
    J.Touch()
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(from + 60), "the outing opens through the dated diary")

    local map = page.plates[1]
    Eq(page.layout, 1, "the crossing is held by one map")
    Check(map.captionFoot < map.slot.y, "the caption clears the top of the map")
    Eq(table.concat({ map.slot.w, map.slot.h }, "x"), "427x250", "the panorama keeps its map footprint")
    Eq(#map.margin, 3, "the campfire and both companions are still readable")
    Eq(#page.links, 3, "each displayed note has a recorded marker")
    local byNote = {}
    for _, item in ipairs(map.margin) do byNote[item.note] = item end
    local lastX = -math.huge
    local places = { "campfire", ally, east }
    for i, link in ipairs(page.links) do
        local note = link.strip
        local item = byNote[note]
        Eq(item.g and item.g.guid or item.kind, places[i], "the note matches its place from west to east")
        local mark = map.campfire.mark
        if item.g then mark = map.where[item.g.moments[1]] end
        Eq(link.mark, mark, "the leader points to this note's recorded marker")
        Check(link.points and link.drawn > 0, "the leader has a visible route")
        Check(note.box[1] > lastX and note.box[2] > map.slot.y + map.slot.h,
            "the notes are spread below the map from west to east")
        lastX = note.box[1]
    end

    local words = map.captionWords
    local measure = words.GetStringHeight
    local height = 28
    function words:GetStringHeight()
        return self:GetText() == "Ag" and measure(self) or height
    end
    ns.UI.RedrawJourneyPage()
    Check(map.captionFoot < map.slot.y, "a two-line caption still fits above the map")
    Eq(#map.margin, 3, "the two-line caption preserves all three notes")
    height = 70
    ns.UI.RedrawJourneyPage()
    words.GetStringHeight = measure
    Check(map.captionFoot > map.slot.y + map.slot.h, "a tall caption moves back below the map")
    Eq(page.notesWritten, 2, "the fallback preserves both companion notes")
    Check(map.campfire and words:GetText():lower():find("campfire", 1, true),
        "the caption still mentions the campfire when its slip no longer fits, and its mark remains")

    local quote = "Bram pointed out the tall stones and showed me a safer road past the boars. "
        .. "We stopped at the well on our way back towards the village."
    ns.Notes.Add(ally, quote, { time = from + 720, where = { mapID = home, x = 0.49, y = 0.51 } })
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(from + 60), "the dated map can be reopened after writing a note")
    local quoted
    for _, item in ipairs(map.margin) do
        if item.g and item.g.guid == ally then quoted = item.note:Quote() end
    end
    Check(quoted and quoted:find(quote, 1, true), "the wider margin keeps the player's full quote visible")
end
