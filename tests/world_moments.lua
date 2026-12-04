local T = ...
local mock, F = T.mock, T.F
local Check, Eq = T.Check, T.Eq
local knockout, retreat = DUEL_WINNER_KNOCKOUT, DUEL_WINNER_RETREAT
DUEL_WINNER_KNOCKOUT = "%1$s has defeated %2$s in a duel"
DUEL_WINNER_RETREAT = "%2$s has fled from %1$s in a duel"

local dead = UnitIsDeadOrGhost
UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return dead(unit) end
    local subject = mock.units[unit]
    return subject and subject.dead or false
end
local ns = T.Boot()
mock.position = { x = 0.44, y = 0.52 }
mock.fire("PLAYER_ENTERING_WORLD")
local j = ns.Journey.Kept()
local function Moments() return ns.Journey.List(j, "worldMoments") end
local function ReadingFrom(from, to)
    local entry = ns.JourneyRecap.Gather(j, from, to or mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID))
    return table.concat(ns.UI.JourneyText.Lines(entry, mock.now), " ")
end
local function Creature(id, name, classification, fallen)
    return { guid = "Creature-0-1-1-1-" .. id .. "-0000000001", isPlayer = false,
        name = { name }, classification = classification, dead = fallen }
end
local first = Creature(12345, "The Ashen Stag", "rareelite")
local fallen = Creature(12346, "The White Hart", "rare", true)
local common = Creature(12347, "River Doe", "normal")

T.Section("automatic sightings give a rare one place in the outing")
first.name[1] = UNKNOWNOBJECT or "Unknown"
mock.SetUnit("nameplate1", first)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Eq(#Moments(), 0, "a nameplate whose creature name is still resolving is not recorded")
first.name[1] = "The Ashen Stag"
mock.SetUnit("target", first)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#Moments(), 1, "a rare comes into view")
local sighting = Moments()[1]
Eq(sighting.kind, "rare", "classify the live sighting")
Eq(sighting.name, "The Ashen Stag", "keep the readable creature name")
Eq(sighting.x, 0.44, "mark the character's position")
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
mock.SetUnit("mouseover", first)
mock.fire("UPDATE_MOUSEOVER_UNIT")
Eq(#Moments(), 1, "target and mouseover of the same rare do not repeat it")
mock.SetUnit("target", fallen)
local formerSubZone = mock.subZone
mock.subZone = "Red Rocks"
mock.fire("PLAYER_TARGET_CHANGED")
mock.subZone = formerSubZone
Eq(Moments()[2] and Moments()[2].kind, "rareFallen", "finding a corpse records a discovery")
local remains = ReadingFrom(Moments()[2].t)
Check(remains:find("At Red Rocks, I found The White Hart dead.", 1, true), "a direct discovery carries the player's observed place")
mock.SetUnit("target", common)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#Moments(), 2, "ordinary beasts are not auto-saved")
local hidden = Creature(12348, "Unseen Hart", "rare")
hidden.visible = false
mock.SetUnit("focus", hidden)
mock.fire("PLAYER_FOCUS_CHANGED")
Eq(#Moments(), 2, "an out-of-range unit token isn't a sighting")

T.Section("marking keeps recent readable context without interrupting play")
mock.now = mock.now + 3
mock.SetUnit("target", nil)
mock.fire("PLAYER_TARGET_CHANGED")
local untilMark = #mock.popups
AdventurersDiary_MarkMoment()
local mark = ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)[1]
Check(mark and mark.marker, "the existing binding records an editable marker")
Eq(mark.subject, "River Doe", "the most recent local target is kept as context")
Eq(mark.x, 0.44, "the marker keeps the player's coordinates")
Eq(#mock.popups, untilMark, "marking never opens an editor")
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, mark, "The herd scattered."), "caption the marker later")
Eq(ns.JournalMemories.GetEncounterNote(ns.ownGUID, mark.ref).subject, "River Doe", "captioning preserves the context")
Eq(ns.JournalMemories.GetEncounterNote(ns.ownGUID, mark.ref).x, 0.44, "captioning preserves the position")

T.Section("only a game duel result with both participants nearby is kept")
local result = "Bram Redfen has defeated Numa in a duel"
mock.SetUnit("nameplate2", F.STRANGER)
mock.fire("CHAT_MSG_SYSTEM", result)
Eq(#Moments(), 2, "a result alone does not locate the duel")
mock.SetUnit("nameplate3", F.FRIEND)
mock.fire("CHAT_MSG_SYSTEM", mock.secret(result))
Eq(#Moments(), 2, "a restricted result stays unread")
mock.fire("CHAT_MSG_SYSTEM", "Bram Redfen has defeated Ulverston Nye in a duel")
Eq(#Moments(), 2, "the user's own duel is not a bystander moment")
local other, surname = ns.NameFromUnit("nameplate3")
if surname then other = other .. " " .. surname end
result = "Bram Redfen has defeated " .. other .. " in a duel"
mock.fire("CHAT_MSG_SYSTEM", result)
Eq(#Moments(), 3, "both participants are observable nearby")
Eq(Moments()[3].winnerGUID, F.STRANGER.guid, "winner matches the nearby player")
Eq(Moments()[3].loserGUID, F.FRIEND.guid, "loser matches the nearby player")
mock.fire("CHAT_MSG_SYSTEM", result)
Eq(#Moments(), 3, "a repeated result is kept once")
mock.now = mock.now + 20
mock.fire("CHAT_MSG_SYSTEM", other .. " has fled from Bram Redfen in a duel")
Eq(Moments()[4] and Moments()[4].kind, "duelFled", "retreat respects the client's argument order")

local duellist = ns.Characters.FullName(F.FRIEND.guid)
local function DuelReading()
    local Text = ns.UI.JourneyText
    local entry = ns.JourneyRecap.Gather(j, Moments()[3].t, mock.now + 1, ns.JourneyRecap.Context(ns.ownGUID))
    return table.concat(Text.Lines(entry, mock.now), " ")
end

T.Section("forgetting a player preserves the readable opponent and the duel outcome")
Check(ns.Characters.Forget(F.STRANGER.guid), "forget the observed winner")
Eq(#Moments(), 4, "the duel remains")
Eq(Moments()[3].winnerGUID, nil, "the first duel drops the forgotten player")
Eq(Moments()[4].winnerGUID, nil, "the retreat drops the forgotten player too")
local partial = DuelReading()
Check(partial:find("I was nearby when " .. duellist .. " lost a duel.", 1, true),
    "the remaining name retains its observed role: " .. partial)
Check(partial:find("I was nearby when " .. duellist .. " fled a duel.", 1, true),
    "the diary distinguishes a retreat from an ordinary loss")
Check(not partial:find("Bram Redfen", 1, true), "the forgotten opponent is absent from both passages")
ns.SetSetting("bufferDays", 1)
ns.Journey.Prune(mock.now + 2 * T.DAY)
Eq(Moments()[3].loserGUID, nil, "a stranger's identity ages out of a retained duel")
ns.Characters.Observe(F.FRIEND.guid, { first = "Numa" })
Eq(Moments()[4].loserGUID, nil, "seeing the player again cannot restore their old identity")
local anonymous = DuelReading()
Check(anonymous:find("I was nearby when a duel ended.", 1, true)
    and anonymous:find("I was nearby when one of the fighters fled a duel.", 1, true),
    "two unnamed records leave only the distinct known outcomes: " .. anonymous)

T.Section("the photo is optional and never owns the note")
local screenshot, pictures = Screenshot, 0
local printMessage, feedback = ns.Print
ns.Print = function(message) feedback = message end
Screenshot = function() pictures = pictures + 1 end
mock.now = mock.now + 1
SlashCmdList.ADVENTURERSDIARY("mark photo")
Eq(pictures, 1, "the photo action requests a game screenshot")
Check(feedback:find("Screenshot requested", 1, true), "a request alone is reported as a request")
Eq(#ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1), 1, "the photo has a marker timestamp")
mock.now = mock.now + 1
SlashCmdList.ADVENTURERSDIARY("mark")
Eq(pictures, 1, "an ordinary marker never takes a screenshot")
local bindingFile = assert(io.open("Bindings.xml"))
local binding = bindingFile:read("*a"):match('<Binding name="SOCIALDIARY_MARK_PHOTO"[^>]*>(.-)</Binding>')
bindingFile:close()
Check(binding ~= nil, "the photo shortcut is registered with the client")
if binding then
    mock.now = mock.now + 1
    local press = assert(loadstring(binding))
    press()
    press()
    Eq(pictures, 3, "rapid binding presses each request a photo")
    mock.fire("SCREENSHOT_FAILED")
    mock.fire("SCREENSHOT_SUCCEEDED")
    Eq(#ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1), 2,
        "unidentified screenshot results cannot change the two deliberate marks")
end
Screenshot = function() error("test screenshot failure") end
mock.now = mock.now + 1
SlashCmdList.ADVENTURERSDIARY("mark photo")
Eq(#ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1), 1, "screenshot failure leaves a marker")
Check(feedback:find("Try your screenshot key", 1, true), "a thrown call offers a manual retry")
Screenshot = nil
SlashCmdList.ADVENTURERSDIARY("mark photo")
Check(feedback:find("Try your screenshot key", 1, true), "an unavailable call offers a manual retry")
ns.Print = printMessage
Screenshot = screenshot

T.Section("paused recording and world transitions discard capture context")
ns.SetSetting("keepRoute", false)
mock.SetUnit("target", Creature(12348, "Another Hart", "rare"))
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#Moments(), 4, "automatic capture follows route recording")
ns.SetSetting("keepRoute", true)
mock.SetUnit("target", nil)
mock.SetUnit("mouseover", nil)
mock.fire("PLAYER_LEAVING_WORLD")
mock.now = mock.now + 1
mock.fire("PLAYER_ENTERING_WORLD")
AdventurersDiary_MarkMoment()
mark = ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)[1]
Check(mark and not mark.subject, "old context does not cross the loading screen")

T.Section("only the same rare spawn can develop from a sighting into a discovery")
mock.now = mock.now + 1
first = Creature(22345, "The Ashen Stag", "rareelite")
mock.SetUnit("target", first)
mock.fire("PLAYER_TARGET_CHANGED")
local encounter = Moments()[5]
local deadAt = mock.now
mock.position = { x = 0.57, y = 0.61 }
first.dead = true
mock.fire("UNIT_FLAGS", "target")
Eq(Moments()[5], encounter, "the later sample develops the original record")
Eq(#Moments(), 5, "a corpse sample of the same spawn creates no extra moment")
Eq(encounter.fallenAt, deadAt, "a dead state sampled in the same second is kept")
Eq(encounter.fallenWhere and encounter.fallenWhere.x, 0.57, "the second observation keeps its own position")
Eq(encounter.x, 0.44, "the original encounter pin stays where the rare was first observed")
mock.fire("UNIT_FLAGS", "target")
Eq(#Moments(), 5, "a repeat of the fallen state is quiet")
mock.now = mock.now + 301
mock.fire("UNIT_FLAGS", "target")
Eq(#Moments(), 5, "keeping the same remains in view does not start a new encounter after five minutes")

local otherSpawn = Creature(22345, "The Ashen Stag", "rareelite")
otherSpawn.guid = otherSpawn.guid:gsub("0000000001$", "0000000002")
mock.SetUnit("target", otherSpawn)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(#Moments(), 6, "a different spawn of the same rare creates its own encounter")
Check(Moments()[6] and not Moments()[6].fallenAt, "the earlier spawn's death does not carry over")
mock.now = mock.now + 301
local unitGUID = UnitGUID
UnitGUID = function(unit)
    if unit == "target" then return mock.secret(otherSpawn.guid) end
    return unitGUID(unit)
end
mock.fire("UNIT_FLAGS", "target")
UnitGUID = unitGUID
ns.Fire("SD_DIARY_CHANGED")
otherSpawn.dead = true
local mapID = mock.mapID
mock.mapID = nil
mock.fire("UNIT_FLAGS", "target")
mock.mapID = mapID
Eq(Moments()[6].fallenAt, mock.now, "a later readable sample develops the same encounter after five minutes")
Eq(Moments()[6].fallenWhere.mapID, nil, "a missing later position does not prevent identifying the spawn")
Eq(#Moments(), 6, "the late development stays on the same record")

T.Section("a surviving winner's name can still carry a duel")
local recordsFrom = mock.now + 1
ns.Journey.Append(j, "worldMoments", { kind = "duel", t = recordsFrom, winnerGUID = F.FRIEND.guid })
ns.Journey.Append(j, "worldMoments", { kind = "duelFled", t = recordsFrom + 1, winnerGUID = F.FRIEND.guid })
local remaining = ns.JourneyRecap.Gather(j, recordsFrom, recordsFrom + 2, ns.JourneyRecap.Context(ns.ownGUID))
local winners = table.concat(ns.UI.JourneyText.Lines(remaining, recordsFrom + 2), " ")
Check(winners:find("I was nearby when " .. duellist .. " won a duel.", 1, true)
    and winners:find("I was nearby when " .. duellist .. "’s opponent fled a duel.", 1, true),
    "a recorded win and an opponent's retreat keep their distinct outcomes: " .. winners)
mock.position = { x = 0.44, y = 0.52 }

T.Section("a deliberate sighting does not turn an earlier proximity sample into the sighting's place")
mock.now = recordsFrom + 50
local hart = Creature(22346, "Silver Hart", "rare")
mock.subZone = "Red Rocks"
mock.SetUnit("nameplate1", hart)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
local nearby = Moments()[#Moments()]
mock.now = mock.now + 3
mock.subZone = "Bloodhoof Village"
mock.SetUnit("target", hart)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(Moments()[#Moments()], nearby, "the deliberate sighting develops the proximity record")
Eq(ReadingFrom(nearby.t, mock.now), "I was near Silver Hart.", "an earlier reading knows only the proximity sample")
local sightingWords = ReadingFrom(nearby.t)
Eq(sightingWords, "I spotted Silver Hart.", "the first proximity location does not become the sighting's location")
mock.now = mock.now + 3
hart.dead = true
mock.fire("UNIT_FLAGS", "target")
local foundWords = ReadingFrom(nearby.t)
Eq(foundWords, "I saw Silver Hart alive and later found it dead.", "the later discovery does not borrow the earlier place either")

T.Section("a living sighting and a nearby corpse have separate evidence")
mock.now = mock.now + 10
local deer = Creature(22347, "Ridge Hart", "rare")
mock.subZone = "Red Rocks"
mock.SetUnit("target", deer)
mock.fire("PLAYER_TARGET_CHANGED")
local began = mock.now
mock.SetUnit("nameplate1", deer)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
mock.SetUnit("target", nil)
mock.fire("PLAYER_TARGET_CHANGED")
mock.now = mock.now + 5
deer.dead = true
mock.fire("UNIT_FLAGS", "nameplate1")
Eq(ReadingFrom(began), "I saw Ridge Hart alive. Later I was near its remains.",
    "seeing the creature alive does not turn a later proximity sample into a discovery")
mock.now = mock.now + 5
mock.subZone = "Bloodhoof Village"
mock.SetUnit("target", deer)
mock.fire("PLAYER_TARGET_CHANGED")
Eq(ReadingFrom(began, mock.now), "I saw Ridge Hart alive. Later I was near its remains.",
    "an earlier reading cannot use the later deliberate discovery")
Eq(ReadingFrom(began), "I spotted Ridge Hart at Red Rocks. Later I found it dead at Bloodhoof Village.",
    "the deliberate discovery uses its own place")

T.Section("background target updates do not extend a manual mark's recent context")
mock.now = mock.now + 20
mock.fire("UNIT_FLAGS", "target")
mock.SetUnit("target", nil)
mock.fire("PLAYER_TARGET_CHANGED")
Check(ns.JournalMemories.MarkMoment(), "mark after clearing the long-held target")
local lateMark = ns.JournalMemories.EncounterNotes(ns.ownGUID, mock.now, mock.now + 1)[1]
Check(lateMark and not lateMark.subject, "the mark does not pick up a target last selected twenty seconds ago")

DUEL_WINNER_KNOCKOUT, DUEL_WINNER_RETREAT = knockout, retreat
UnitIsDeadOrGhost = dead

T.Section("a late or missing screenshot result cannot move or restore a photo mark")
mock.now = mock.now + 1
local at, me = mock.now, ns.ownGUID
SlashCmdList.ADVENTURERSDIARY("mark photo")
local mark = ns.JournalMemories.EncounterNotes(me, at, at + 1)[1]
local zone = mock.zone
mock.zone = "Another Vale"
mock.now = at + 60
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.RunTimers()
mock.fire("PLAYER_LOGOUT")
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(mark.zone, zone, "the photo mark keeps the zone at the press")
Eq(ns.JournalMemories.GetEncounterNote(me, mark.ref).at, at, "the original mark keeps the request time")
ns.WipeData()
mock.fire("SCREENSHOT_SUCCEEDED")
Eq(ns.JournalMemories.GetEncounterNote(me, mark.ref), nil, "a late result cannot restore a wiped photo mark")
