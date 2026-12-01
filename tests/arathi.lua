local T = ...
local mock, F = T.mock, T.F
local Check, Eq = T.Check, T.Eq
local ns = T.Boot()
local Matches, YD = ns.Matches, ns.UI.YourDiary

T.Section("base readings, a fight and a death are kept without inventing a place")
local states = { 1609, 1615 }
_G.C_AreaPoiInfo = {
    GetAreaPOIForMap = function(id) if id == 1461 then return states end end,
    GetAreaPOIInfo = function(_, id)
        local stables = id < 1614
        return { name = stables and "Stables" or "Blacksmith" }
    end,
}
_G.GetNumBattlefieldScores = function() return 1 end
_G.C_PvP = {
    GetScoreInfo = function() return { name = "Scoreboard Only", faction = 1, guid = F.HOSTILE.guid } end,
}
mock.inInstance, mock.instanceType, mock.instanceID = true, "pvp", 529
mock.instanceName, mock.zone, mock.subZone = "Arathi Basin", "Arathi Basin", "Stables"
mock.fire("ZONE_CHANGED_NEW_AREA")
local match = Matches.Current()
Check(match and match.map == 529, "entering Arathi starts its match")
mock.now = mock.now + 12
states = { 1610, 1615 }
mock.fire("AREA_POIS_UPDATED")
mock.fire("AREA_POIS_UPDATED")
Matches.Fight(match, { t = 12, dur = 5, us = { "0" } })
mock.now = mock.now + 10
mock.subZone = "The road"
mock.fire("ZONE_CHANGED")
Matches.Death(match, mock.now)

local view = ns.Arathi.View(match)
Eq(view.bases[1].state, 1, "the latest detected base state")
Eq(view.bases[1].fights, 1, "the evidenced location of a fight")
Eq(view.bases[1].deaths, 0, "an unplaced death is kept away from the earlier base")
Eq(#view.events, 5, "two initial readings, one change, one fight and one death")
Eq(view.events[5].kind, "death", "death remains available in the event list")
Eq(view.events[5].base, nil, "away from a named base, no base is invented")
Matches.Fight(match, { t = 8, dur = 2, us = { "0" } })
view = ns.Arathi.View(match)
Eq(view.events[3].kind, "fight", "later recording can add an earlier event")
Eq(view.events[3].base, nil, "a gap between samples leaves the location unknown")

T.Section("scoreboard association is separate from direct sightings")
local roster = Matches.Players(match)
Eq(roster[1].guid, F.HOSTILE.guid, "a scoreboard entry still belongs to the match")
Eq(#ns.Sightings.For(F.HOSTILE.guid), 0, "the scoreboard does not create a sighting")
ns.db.settings.detectSightings = true
mock.SetUnit("target", F.HOSTILE)
_G.UnitIsVisible = function() return false end
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#ns.Sightings.For(F.HOSTILE.guid), 0, "a target the client cannot see does not create a sighting")
mock.SetUnit("nameplate1", F.STRANGER)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(#ns.Sightings.For(F.STRANGER.guid), 1, "a directly observed player is seen in the match")
Eq(#ns.Sightings.For(F.HOSTILE.guid), 0, "the other scoreboard player stays out of Recently Nearby")
local day = ns.Sightings.DayEntries(ns.DayStart(mock.now))
Eq(#day, 1, "Recently Nearby contains only the directly observed player")
Eq(day[1].guid, F.STRANGER.guid, "Recently Nearby lists the seen player")
mock.SetUnit("nameplate2", F.STRANGER2)
_G.UnitCanAttack = function() return nil end
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
Eq(#ns.Sightings.For(F.STRANGER2.guid), 0, "an unreadable reaction does not count as a friendly sighting")
_G.UnitCanAttack = function(_, unit) return unit == "nameplate2" end
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
local hostile = ns.Sightings.For(F.STRANGER2.guid)
Check(hostile[1] and hostile[1].hostile, "an attackable player is recorded separately as hostile")

T.Section("duplicate direct events skip the recording work and still notice hostility")
local where, record = ns.Where, ns.Sightings.Record
local locationReads, recordingCalls = 0, 0
ns.Where = function(...)
    locationReads = locationReads + 1
    return where(...)
end
ns.Sightings.Record = function(...)
    recordingCalls = recordingCalls + 1
    return record(...)
end
mock.now = mock.now + 5
mock.SetUnit("mouseover", F.STRANGER)
_G.UnitIsVisible = function() return true end
mock.fire("UPDATE_MOUSEOVER_UNIT")
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(locationReads, 0, "recent duplicate events do not reread the location")
Eq(recordingCalls, 0, "recent duplicate events do not update a sighting")
_G.UnitCanAttack = function() return true end
mock.fire("UPDATE_MOUSEOVER_UNIT")
Eq(recordingCalls, 1, "a newly hostile player is recorded immediately")
Check(ns.Sightings.For(F.STRANGER.guid)[1].hostile, "the sighting becomes hostile")
mock.fire("UPDATE_MOUSEOVER_UNIT")
Eq(recordingCalls, 1, "an unchanged hostile player is also throttled")
mock.now = mock.now + 60
mock.fire("UPDATE_MOUSEOVER_UNIT")
Eq(locationReads, 2, "the next observation interval rereads the location")
Eq(recordingCalls, 2, "a sighting is recorded again after the interval")
ns.Where, ns.Sightings.Record = where, record

T.Section("the Current match link opens an active match with no chapter history")
ns.UI.SetJournalView("journey")
ns.UI.OpenJournal()
local page = ns.UI.JourneyPage()
Check(page.mode ~= "match", "opening the diary preserves the reader's view")
local function Shortcut()
    for _, item in ipairs(page.items or {}) do
        if item.chapterKey == "current-match" then return item end
    end
end
Check(Shortcut(), "Your Diary offers Current match even without a chapter to link from")
YD.OpenItem(Shortcut())
Eq(page.mode, "match", "the shortcut opens the area page")
Eq(page.matchId, match.id, "the right match opens")
local function Part(key)
    for _, part in ipairs(YD.MatchParts()) do if part.pad.key == key then return part end end
end
Check(Part("arathi:base:1"), "Stables can be reached through the ordinary match focus model")
local function Shows(list, words)
    for i = 1, list and list.n or 0 do
        if list[i]:GetText() == words then return true end
    end
end
Check(Shows(page.bg.used.arathiText, "Alliance holds"), "ownership is visible as text as well as color")
Check(Shows(page.bg.used.arathiText, "Death (Unknown base)"), "unplaced events are explicitly visible in the match record")
Check(page.bg.used.stroke.n <= 30, "the base map and shared strokes stay within a small texture budget")
Check(Part("stub"), "the scoreboard has a direct link")
Part("stub").frame:Click("LeftButton")
Eq(page.matchBoard, match.id, "the board opens over the map")
Check(Shows(page.bg.used.rosterRelationship, "Same match"), "the scoreboard visibly labels the relationship")
Check(Part("story"), "the board has a way back to the map")
Part("story").frame:Click("LeftButton")
Eq(page.matchBoard, nil, "returning from the board restores the map")
Check(Part("arathi:base:1"), "the base marker is restored")
states = { 1611, 1615 }
mock.fire("AREA_POIS_UPDATED")
Check(Shows(page.bg.used.arathiText, "Horde holds"), "a live base change refreshes the map already open")
Check(Part("arathi:next"), "the added event opens a next page rather than overflowing the record")
Part("arathi:next").frame:Click("LeftButton")
Check(Part("arathi:event:7"), "the next page shows the remaining event")
Part("arathi:previous").frame:Click("LeftButton")
Check(Part("arathi:event:1"), "Previous returns to the first recorded event")

T.Section("the controller follows Current match and passive updates don't navigate")
ns.UI.CloseJournal()
ns.db.settings.openOnRun = false
ns.UI.OpenJournal()
Check(Shortcut(), "the Current match shortcut is independent of the dungeon-opening preference")
local before = page.mode
states = { 1612, 1615 }
mock.fire("AREA_POIS_UPDATED")
Eq(page.mode, before, "a passive base update leaves a reader on their current page")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local Pad = ns.UI.Pad
Check(Pad.Top().focus:Focus("current-match", "left"), "controller input reaches Current match on the left page")
local catcher = Pad.Catcher(ns.UI.JournalFrame())
mock.PadPress(catcher, "PAD1", true)
mock.PadPress(catcher, "PAD1", false)
Eq(page.mode, "match", "the explicit shortcut opens the area page")
Eq(page.matchId, match.id, "the explicit shortcut opens the active match")
Eq(Pad.Top().focus:Current().key, "title", "controller focus lands on the opened page")

T.Section("the current shortcut goes away after leaving, while the match remains readable")
mock.inInstance, mock.instanceType = false, "none"
mock.fire("ZONE_CHANGED_NEW_AREA")
Eq(Matches.Current(), nil, "exiting clears the current match")
Check(not Shortcut(), "Current match is removed when there is no active match")
Check(Part("arathi:base:1"), "an open match remains on its map when the match ends")
