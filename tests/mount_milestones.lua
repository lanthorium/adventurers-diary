local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local APPRENTICE, JOURNEYMAN = 33388, 33391
local known, mounted, active, passenger = {}, false, nil, false
local secretName

_G.Enum = { SpellBookSpellBank = { Player = 0 } }
_G.C_SpellBook = { IsSpellKnown = function(spell) return known[spell] end }
_G.C_Spell = { GetSpellName = function(spell)
    return spell == APPRENTICE and "Apprentice Riding" or spell == JOURNEYMAN and "Journeyman Riding" or nil
end }
_G.C_MountJournal = {
    GetMountIDs = function() return { 17, 18 } end,
    GetMountInfoByID = function(id)
        local name = id == 17 and (secretName or "Chestnut Mare") or "Swift White Steed"
        return name, 40000 + id, 1, active == id, true, 1, false, false, 1, false, true, id
    end,
}
_G.IsMounted = function() return mounted end
_G.UnitInVehicle = function() return passenger end

local ns = T.Boot()
local Journey, Text = ns.Journey, ns.UI.JourneyText
local start = ns.DayStart(mock.now) + 10 * 3600
mock.now = start
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Stonebrook Ford"
mock.SetUnit("player", F.Like(F.SELF, { level = 43 }))

local function Enter()
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
end

local function At(seconds, x, y)
    mock.now = mock.now + seconds
    mock.world, mock.position = { x = x, y = y }, { x = x / 5000, y = y / 3333 }
    ns._test.JourneyTick()
end

local function Records()
    return Journey.List(Journey.Mine(), "mountMilestones")
end

local function Learn(spell, perk)
    mock.fire("LEARNED_SPELL_IN_SKILL_LINE", spell, 7, perk)
end

Section("known riding at login is baseline only")
known[APPRENTICE], known[JOURNEYMAN] = true, false
At(0, 1000, 1000)
Enter()
Learn(APPRENTICE, false)
Eq(#Records(), 0, "an already known rank does not get a new date")

Section("a riding lesson needs an exact learn event and a readable change")
mock.fire("PLAYER_LEAVING_WORLD")
known[APPRENTICE] = false
Enter()
Learn(APPRENTICE, true)
Learn(APPRENTICE, mock.secret(false))
Learn(APPRENTICE, false)
Eq(#Records(), 0, "an event without a confirmed known spell does not record a lesson")
known[APPRENTICE] = true
mock.subZone = "Another Stop"
mock.RunTimers()
mock.subZone = "Stonebrook Ford"
Learn(APPRENTICE, false)
Eq(#Records(), 1, "the confirmed rank is recorded exactly once")
Eq(Records()[1].spellID, APPRENTICE, "the lesson identifies the observed rank")
Check(Records()[1].diaryRecordID, "the lesson receives a durable diary identity")

Section("a mounted state and an account collection notification do not yet establish a ride")
mock.fire("NEW_MOUNT_ADDED", 17)
mounted, active = true, 17
At(5, 1000, 1000)
At(5, 1000, 1000)
Eq(#Records(), 1, "being mounted and stationary does not create a ride")

passenger = true
At(5, 1050, 1000)
passenger = false
secretName = mock.secret("Chestnut Mare")
At(5, 1100, 1000)
secretName = nil
At(5, 1150, 1000)
Eq(#Records(), 1, "passenger and restricted identity samples cannot start a ride")
At(5, 1390, 1000)
Eq(#Records(), 1, "a position jump does not prove a ride")
mounted = false
mock.fire("PLAYER_MOUNT_DISPLAY_CHANGED")
mounted = true
mock.fire("PLAYER_MOUNT_DISPLAY_CHANGED")
At(5, 1440, 1000)
Eq(#Records(), 1, "dismounting and remounting breaks continuity between samples")
At(5, 1490, 1000)
Eq(#Records(), 2, "the same named active mount on two continuous moving samples is recorded")
Eq(Records()[2].mountID, 17, "the ride identifies the active mount")
Check(Records()[2].diaryRecordID, "the ride receives a durable diary identity")

Section("the first observed ride is a character milestone across a world reload")
mock.fire("PLAYER_LEAVING_WORLD")
Enter()
active = 18
At(5, 1490, 1000)
At(5, 1540, 1000)
Eq(#Records(), 2, "another ride cannot duplicate the first ride milestone")

Section("a higher confirmed riding rank remains an independent lesson")
known[JOURNEYMAN] = true
Learn(JOURNEYMAN, false)
Eq(#Records(), 3, "the higher rank is recorded independently")
local j = Journey.Mine()
local function Reading()
    local outing = ns.JourneyRecap.Gather(j, start, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID), nil, true)
    local result = Text.OutingStory(outing, mock.now, {}, Text.PlanOuting(outing, j))
    return table.concat(result.lines, " ")
end
local words = Reading()
Check(words:find("At Stonebrook Ford, I learned Apprentice Riding, rode Chestnut Mare and learned Journeyman Riding.", 1, true),
    "the lesson uses the location of the learn event, and nearby actions share the place: " .. words)
Check(not words:find("my first", 1, true), "the diary does not claim an unobserved lifetime first")

Section("older rides use only the place on their original record")
local ride = Records()[2]
ride.subZone = nil
Journey.Touch()
Check(Reading():find("I rode Chestnut Mare in Mulgore.", 1, true), "a ride with only a recorded zone uses that zone")
Check(Reading():find("I learned Apprentice Riding at Stonebrook Ford.", 1, true),
    "the lesson keeps its own location when the ride has different place evidence")
ride.mapID = nil
Journey.Touch()
Check(Reading():find("I rode Chestnut Mare.", 1, true), "a ride without a recorded place does not borrow one")

Section("older lessons use only their retained place")
local lesson = Records()[1]
lesson.subZone = nil
Journey.Touch()
Check(Reading():find("I learned Apprentice Riding in Mulgore.", 1, true), "an older lesson can have just a recorded zone")
lesson.mapID = nil
Journey.Touch()
Check(Reading():find("I learned Apprentice Riding.", 1, true), "an older lesson without a place stays readable")

Section("an older pair of rides keeps both original deeds")
ride.mapID, ride.subZone = 1412, "Stonebrook Ford"
local otherRide = Records()[3]
otherRide.kind, otherRide.name, otherRide.mountID = "ride", "Swift White Steed", 18
Journey.Touch()
Check(Reading():find("I rode Chestnut Mare at Stonebrook Ford. I rode Swift White Steed at Stonebrook Ford.", 1, true),
    "an unrecognised sequence keeps every recorded ride readable")
