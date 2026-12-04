local T = ...
local ns = T.Boot()
local mock, Eq, Check = T.mock, T.Eq, T.Check
local Diary = ns.UI.YourDiary
local day = ns.DayStart(mock.now)
local at, later = day + 9 * 3600, day + 18 * 3600
local route = ns.Journey.Begin(ns.ownGUID, at, 10, 1412)
local function stop(t, label)
    return { kind = "stop", from = t, to = t + 300, subZone = label, mapID = 1412,
        seconds = 300, act = { resting = 200 } }
end
route.segments = { stop(at, "Copper Lane"), stop(later, "Private Hollow") }
table.insert(route.segments, 1, { kind = "flight", from = at - 300, to = at + 10, mapID1 = 1436, mapID2 = 1412 })
route.sittings = ns.Sittings.Lines({ { from = at, to = at + 300, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() },
    { from = later, to = later + 300, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
local where = { mapID = 1412, subZone = "Copper Lane" }
ns.Characters.Observe(T.F.FRIEND.guid, { first = "Zora", surname = "Reed" })
ns.Characters.Observe(T.F.PUG.guid, { first = "Ivo", surname = "Stone" })
ns.Characters.Observe(T.F.STRANGER.guid, { first = "Elva", surname = "Brook" })
ns.Sessions.New({ source = "group", startedAt = at - 900, endedAt = later + 200, participants = {
    [T.F.PUG.guid] = { since = at + 150, last = at + 200, seconds = 50 },
    [T.F.STRANGER.guid] = { since = later + 80, last = later + 190, seconds = 110 },
} })
ns.Campfire.Add(route, at + 90, where)
ns.Interactions.Add(T.F.FRIEND.guid, "trade", { time = at + 110, where = where,
    context = { tradeId = 51 } })
mock.now = later + 650
ns.Journey.Touch()
ns.UI.ShowJournal(nil, "journey")
assert(Diary.OpenOutingAt(at))
local page = ns.UI.JourneyPage()
local function entry() return page.recap.entries[page.open] end
local note = "Příště u lípy | doslova. " .. string.rep("星", 30)
local function write(t, words)
    assert(ns.JournalMemories.SetOutingNote(ns.ownGUID, day, t, words))
    ns.UI.RefreshJourneyPage(false)
end
write(at, note)
write(later, "Other outing secret")
local Export = assert(Diary.OutingExport, "single-outing export is registered")
local token = assert(Export.Capture(page, entry()))
local initial = assert(Export.Render(token, {}))
Check(initial:find("Campfires", 1, true), "a private copy still gives the outing's recorded activities")
local choices = { names = "Zora Reed", notes = note, locations = "Copper Lane", times = ns.UI.Format.Clock(at) }
for key, wanted in pairs(choices) do
    Check(not initial:find(wanted, 1, true), "default leaves out " .. key)
    local options = { [key] = true }
    local words = assert(Export.Render(token, options))
    Check(words:find(wanted, 1, true), "independently include " .. key .. " in " .. words)
    for other, omit in pairs(choices) do
        if other ~= key then Check(not words:find(omit, 1, true), key .. " does not enable " .. other) end
    end
end
local all = { names = true, notes = true, locations = true, times = true, details = true }
local complete = assert(Export.Render(token, all))
Check(complete:find(ns.UI.Format.Clock(at + 10), 1, true) and complete:find("Flight arrival", 1, true)
    and not complete:find("Flight departure", 1, true), "only the endpoint observed inside the selected outing is exported")
Check(complete:find("Ivo Stone", 1, true) and not complete:find("Elva Brook", 1, true),
    "an earlier session contributes only independently observed members of this outing")
Check(complete:find(ns.UI.Format.Clock(at + 110), 1, true), "details preserve the selected trade's time")
Check(not complete:find("Private Hollow", 1, true) and not complete:find("Other outing secret", 1, true),
    "every output section stays with the single selected outing")
Eq(Export.Render(token, all), complete, "identical preview and copy projections")
local _, expires = Export.Render(token, all)
local now = mock.now
Check(expires and expires > now, "the native copy can expire at a retained source's deadline")
mock.now = expires + 1
local expired = assert(Export.Render(token, all))
Check(not expired:find("Zora Reed", 1, true), "copy rechecks expired trade membership without a journal write")
mock.now = now
write(at, "")
local changed = Export.Render(token, all)
Check(not changed or not changed:find(note, 1, true), "removed author text cannot be exported from a previous view")
local refreshed = assert(Export.Capture(page, entry()))
local owner = ns.ownGUID
ns.ownGUID = T.F.STRANGER.guid
Eq(Export.Render(refreshed, all), nil, "the current character must own the book and its source")
ns.ownGUID = owner
assert(Diary.OpenOutingAt(later))
Eq(Export.Render(refreshed, all), nil, "an old action cannot export the next outing")

local early = at - 5 * T.DAY
local archive = { version = 1, journal = { { id = 9123, t = early, title = "The Copper Gate", zone = "Low Hill" } } }
ns.db.chronicleArchive = { [owner] = archive }
ns.Touch()
ns.UI.RefreshJourneyPage(false)
assert(Diary.OpenOutingAt(early))
local historical = assert(Export.Capture(page, entry()))
local facts = assert(Export.Render(historical, { details = true }))
Check(facts:find("Quest turned in", 1, true) and not facts:find("The Copper Gate", 1, true),
    "an earlier quest-only outing exports its outcome without a name or named place")
local withTitle = assert(Export.Render(historical, all))
Check(withTitle:find("The Copper Gate", 1, true) and withTitle:find("Low Hill", 1, true),
    "the selected older quest and its known location appear with permission")
archive.journal[1] = nil
local removed = Export.Render(historical, all)
Check(not removed or not removed:find("The Copper Gate", 1, true), "a deleted external source cannot be copied")

archive.journal = {
    { id = 9123, t = early, title = "The Copper Gate" },
    { id = 9124, t = early + 60, title = "The Silver Gate" },
}
archive.levelEstimates = { { from = early - 10, to = early + 60, low = 1, high = 3 },
    { from = early + 60, to = early + 120, low = 3, high = 5 } }
ns.Touch()
ns.UI.RefreshJourneyPage(false)
assert(Diary.OpenOutingAt(early + 60))
local dated = assert(Export.Capture(page, entry()))
Diary.ToggleOrder()
Eq(Export.Render(dated, all), nil, "switching to a narrower historical stage invalidates the dated preview")
assert(Diary.OpenOutingAt(early + 60))
local staged = assert(Export.Capture(page, entry()))
local stageText = assert(Export.Render(staged, all))
Check(stageText:find("The Silver Gate", 1, true) and not stageText:find("The Copper Gate", 1, true),
    "export stays inside the selected estimated-level stage")
