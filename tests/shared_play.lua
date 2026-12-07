local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local ns = T.Boot(true)
local History, Journey = ns.History, ns.Journey
local me, start = ns.ownGUID, ns.DayStart(mock.now) + 3600
local j = Journey.Begin(me, start - 5, 12, 1412)
local alda = F.Like(F.FRIEND, { name = { "Alda", "Reed" } })
local mira = F.Like(F.STRANGER, { name = { "Mira", "Walker" } })
local bystander = F.Like(F.PUG, { name = { "Aster", "Pine" } })

_G.CheckInteractDistance = function(unit) return mock.units[unit] and mock.units[unit].close ~= false end
mock.zone, mock.subZone, mock.mapID = "Mulgore", "Bloodhoof Village", 1412
mock.position = { x = 0.42, y = 0.36 }
mock.SetUnit("target", alda)
mock.SetUnit("party1", alda)
mock.SetUnit("party2", mira)
mock.SetUnit("nameplate1", bystander)
mock.groupSize = 3
mock.now = start

local line = 0
local function Emote(who, text, event)
    line = line + 1
    mock.fire(event or "CHAT_MSG_TEXT_EMOTE", text, "", "", "", "", "", 0, 0, "", 0, line, who)
end

local function Records() return Journey.List(j, "sharedPlay") end
local function Where() return ns.Where() end

Section("gestures require a directed return from the same player")
Emote(me, "You wave at Alda Reed.")
Emote(mira.guid, "Mira Walker waves at you.")
Emote(alda.guid, "Alda Reed waves at Aster Pine.")
Emote(alda.guid, "Alda Reed waves at you.", "CHAT_MSG_EMOTE")
Eq(#Records(), 0, "one-way, third-person and typed emotes cannot complete the pair")
mock.now = start + 4
Emote(alda.guid, "Alda Reed waves at you.")
Eq(#Records(), 1, "reciprocal game messages keep a shared moment")
Eq(Records()[1].guid, alda.guid, "the matched recipient is represented by GUID")
Emote(me, "You wave at Alda Reed.")
Emote(alda.guid, "Alda Reed waves at you.")
Eq(#Records(), 1, "gesture spam stays one moment")

Section("ambient play counts for nearby company who also joined in")
mock.now = start + 30
Check(ns.Diary.Add(alda.guid, { quiet = true }), "ink in the companion for durable personal history")
ns.Characters.ObserveUnit("nameplate1")
Check(ns.Diary.Add(bystander.guid, { quiet = true, tags = { "foe" } }), "keep the rival's People page")
Check(ns.Diary.HasTag(bystander.guid, "foe"), "the saved bystander is marked as a foe")
Emote(alda.guid, "Alda Reed bursts into dance.")
Emote(bystander.guid, "Aster Pine bursts into dance.")
Emote(me, "You burst into dance.")
mock.now = mock.now + 1
Emote(mira.guid, "Mira Walker bursts into dance.")
Eq(#Records(), 3, "two nearby party members danced in the player's round")
Eq(Records()[2].kind, "dance", "the activity has a typed value")
Check(Records()[2].diaryRecordID and Records()[2].diaryRecordID == Records()[3].gathering,
    "both participants join the same scene")
Eq(#(ns.Interactions.For(bystander.guid) or {}), 0, "an unrelated person in the diary is still a bystander")
local aldaRows = ns.Interactions.For(alda.guid)
Check(not aldaRows[#aldaRows].excerpt, "no player chat or emote text is stored")
local together
for _, item in ipairs(ns.Timeline.For(alda.guid)) do
    if item.row == aldaRows[#aldaRows] then together = ns.UI.StoryText.For(item, alda.guid); break end
end
Check(together and together.passage == "I danced with Alda Reed.",
    "Together Diary tells the interaction from the person's timeline")

Section("history links people and places to the same recorded moment")
local facts = History.Query(me, { domain = "sharedPlay", subject = { kind = "person", id = alda.guid }, checkpoint = false })
Eq(#facts.rows, 2, "Alda's history connects both actions")
local place = History.Query(me, { domain = "sharedPlay",
    subject = { kind = "place", id = 1412, subZone = Where().subZone }, checkpoint = false })
Eq(#place.rows, 3, "the place connects to all three recorded participants and actions")
local history = ns.UI.YourDiary.SubjectHistory.Reading(me, { kind = "person", id = alda.guid })
local seen = {}
for _, row in ipairs(history.rows) do seen[row.words] = true end
Check(seen["I danced with Alda Reed."], "the person's graph history reads as diary prose")
local activity = ns.UI.YourDiary.SubjectHistory.Reading(me, { kind = "activity", id = "sharedPlay" })
Eq(activity.name, "Shared play", "the same evidence is readable by activity")

Section("the outing and Copy read the shared actions once and in order")
local Diary = ns.UI.YourDiary
local original = StaticPopup_Show
_G.StaticPopup_Show = function(...)
    local dialog = original(...)
    dialog.EditBox = { SetMultiLine = function() end, SetFocus = function() end, HighlightText = function() end,
        SetText = function(self, value) self.text = value end }
    return dialog
end
local function Copy(at)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at), "open the dated story")
    local page = ns.UI.JourneyPage()
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    return mock.popups[#mock.popups].EditBox.text
end
mock.now = start + 100
local words = Copy(start + 30)
local wave = words:find("I waved to Alda Reed, who waved back.", 1, true)
local dance = words:find("I danced with Alda Reed and Mira Walker.", 1, true)
Check(wave and dance and wave < dance, "the greeting and group dance appear in the dated account")
Check(not words:find("I danced", dance + 1, true), "the group dance appears once")

Section("another day's play can call back to an exact earlier fact")
mock.now = start + T.DAY
Emote(me, "You dance with Alda Reed.")
Emote(alda.guid, "Alda Reed dances with you.")
mock.now = mock.now + 100
local later = Copy(start + T.DAY)
Check(later:find("I danced with Alda Reed again.", 1, true), "the earlier shared dance is recalled")
local recap = ns.JourneyRecap.Gather(j, start + T.DAY, mock.now, ns.JourneyRecap.Context(me), nil, true)
local plan = ns.UI.JourneyText.PlanOuting(recap, j)
local beat = plan.stories[recap][1]
Eq(beat.relatedAt, start + 30, "the story links to the earlier dated gathering")
Check(beat.relatedAvailable(), "the link resolves that exact fact through history")
Check(beat.claims and #beat.claims[1].sources == 2, "the repeat sentence depends on both facts")
local refs = { History.Ref(Records()[2]), History.Ref(Records()[4]) }
local support = ns.PublishedBook.Dependencies(me, refs)
local claims, complete = ns.PublishedBook.Claims(me, beat.text, beat.claims, support, History.Ref)
Check(complete and #claims[1].sources == 2, "both observed actions certify the published sentence")

Section("a nearby shared drink connects to the dance in the same story")
mock.now = start + 2 * T.DAY
ns.SharedDrinks.Save(j, mira.guid, {}, Where())
mock.now = mock.now + 30
Emote(me, "You dance with Mira Walker.")
Emote(mira.guid, "Mira Walker dances with you.")
mock.now = mock.now + 100
local afterDrink = Copy(start + 2 * T.DAY + 30)
Check(afterDrink:find("I had a drink with Mira Walker in Bloodhoof Village. We danced again afterwards.", 1, true),
    "one paragraph carries the drink and the linked dance without repeating the companion: " .. afterDrink)
local drink = ns.Journey.List(j, "sharedDrinks")[1]
Check(ns.Diary.Add(mira.guid, { quiet = true, tags = { "friend" } }), "retain the companion for publication")
local sceneEntry = ns.JourneyRecap.Gather(j, drink.t, mock.now + 1, ns.JourneyRecap.Context(me), nil, true)
local Text = ns.UI.JourneyText
local scene = Text.OutingStory(sceneEntry, mock.now, {}, Text.PlanOuting(sceneEntry, j))
local joined
for _, paragraph in ipairs(scene.lineEvidence) do
    if paragraph.text:find("We danced again afterwards.", 1, true) then joined = paragraph; break end
end
Check(joined and #joined.group == 2, "one readable scene keeps both earlier actions")
local refs = { History.Ref(drink), History.Ref(Records()[3]), History.Ref(Records()[5]) }
local support = ns.PublishedBook.Dependencies(me, refs)
local proof, complete = ns.PublishedBook.Claims(me, joined.text, joined.claims, support, History.Ref)
Check(complete and #proof == 2 and proof[1].sources[1].ref == History.Ref(drink)
    and proof[2].sources[3].ref == History.Ref(drink)
    and proof[1].first == proof[2].first and proof[1].last == proof[2].last,
    "the drink and the dance share a span while keeping their own evidence")

local note = { ref = "shared_drink:" .. drink.diaryRecordID, at = drink.t, mapID = drink.mapID }
local Memories = ns.JournalMemories
Check(Memories.SetEncounterNote(me, note, "The inn was quiet."), "attach words to the drink")
local withNote = Copy(start + 2 * T.DAY + 30)
Check(withNote:find("Your note\nThe inn was quiet.\n\nI danced with Mira Walker again after our drink.", 1, true),
    "a note stays with the drink and the separate dance still names its companion: " .. withNote)
Check(Memories.SetEncounterNote(me, note, ""), "remove the fixture note before the later comparisons")
Journey.Append(j, "outingAtmosphere", { kind = "rain", t = drink.t + 5, observedSince = drink.t,
    subZone = drink.subZone }, Where())
local inRain = Copy(start + 2 * T.DAY + 30)
Check(inRain:find("I was out in a downpour.\n\nI danced with Mira Walker again after our drink.", 1, true),
    "a dance after the drink does not read as a dance after the rain: " .. inRain)
local drinkHistory = Diary.SubjectHistory.Reading(me, { kind = "activity", id = "sharedDrinks" })
Check(drinkHistory and drinkHistory.name == "Shared drinks" and #drinkHistory.rows > 0,
    "both forms of shared play are readable as source facts in Histories")
mock.now = start + 3 * T.DAY
ns.SharedDrinks.Save(j, mira.guid, {}, Where())
mock.now = mock.now + 30
mock.position = { x = 0.6, y = 0.36 }
Emote(me, "You dance with Mira Walker.")
Emote(mira.guid, "Mira Walker dances with you.")
mock.now = mock.now + 100
local differentPlace = Copy(start + 3 * T.DAY + 30)
Check(differentPlace:find("I danced with Mira Walker again.", 1, true),
    "a drink elsewhere does not supply local scene context")

Section("a drink between the two emotes does not precede the dance")
mock.now = start + 4 * T.DAY
Emote(me, "You dance with Mira Walker.")
mock.now = mock.now + 5
ns.SharedDrinks.Save(j, mira.guid, {}, Where())
mock.now = mock.now + 5
Emote(mira.guid, "Mira Walker dances with you.")
mock.now = mock.now + 100
local between = Copy(start + 4 * T.DAY + 10)
Check(between:find("I danced with Mira Walker again.", 1, true), "the dance started before the drink")

Section("play in a district retains a place edge on the zone map")
mock.now = start + 5 * T.DAY
mock.mapID, mock.mapNames[2000], mock.mapTypes[2000], mock.mapParents[2000] = 2000, "An Inn", 4, 1412
Emote(me, "You bow before Mira Walker.")
Emote(mira.guid, "Mira Walker bows before you.")
Eq(Records()[#Records()].mapID, 1412, "the district is projected onto its parent zone")
Check(Records()[#Records()].x ~= nil, "the scene has a projected place")
mock.now = mock.now + 60
Check(Copy(start + 5 * T.DAY):find("Mira Walker and I bowed to each other.", 1, true),
    "a tied timestamp does not say who bowed first")

Section("friends can play together in a city without being grouped")
mock.now = start + 6 * T.DAY
mock.mapID, mock.zone, mock.subZone, mock.groupSize = 1454, "Orgrimmar", "Valley of Strength", 0
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.SetUnit("target", mira)
mock.fire("ZONE_CHANGED_NEW_AREA")
Check(ns.Diary.HasTag(mira.guid, "friend"), "the companion is already kept as a friend")
Emote(me, "You cheer!")
Emote(mira.guid, "Mira Walker cheers!")
Eq(Records()[#Records()].kind, "cheer", "a shared cheer in the city belongs to the outing")

ns.ForgetEverywhere(alda.guid)
local forgotten = History.Query(me, { domain = "sharedPlay", subject = { kind = "person", id = alda.guid }, checkpoint = false })
Eq(#forgotten.rows, 0, "forgetting removes the person's graph edges")
Check(not beat.relatedAvailable(), "an erased fact cannot be followed from the old story")
Check(Copy(start + 31):find("I danced with Mira Walker.", 1, true), "the other participant's part of the dance survives")

Section("more returned gestures and laughter belong in the diary")
local when = start + 7 * T.DAY
mock.now = when
mock.SetUnit("target", mira)
local old = #Records()
Emote(me, "You salute Mira Walker with respect.")
Emote(mira.guid, "Mira Walker salutes Aster Pine with respect.")
Emote(mira.guid, "Mira Walker salutes you with respect.", "CHAT_MSG_EMOTE")
Eq(#Records(), old, "a third-person salute or typed lookalike is not a reply")
mock.now = when + 121
Emote(mira.guid, "Mira Walker salutes you with respect.")
mock.now = mock.now + 4
Emote(me, "You salute Mira Walker with respect.")
Eq(#Records(), old + 1, "a returned salute is recorded")
Eq(Records()[old + 1].kind, "salute", "the salute has its own activity")

Emote(mira.guid, "Mira Walker hugs you.")
Emote(me, "You hug Mira Walker.")
Emote(me, "You give Mira Walker a high five!")
Emote(mira.guid, "Mira Walker gives you a high five!")
Eq(Records()[old + 2].kind, "hug", "a return in either order is a hug")
Eq(Records()[old + 3].kind, "highfive", "mutual high fives are recorded")

Emote(bystander.guid, "Aster Pine laughs.")
Emote(me, "You laugh.")
Emote(mira.guid, "Mira Walker laughs at you.")
Eq(#Records(), old + 3, "background and targeted laughter do not form a shared laugh")
Emote(mira.guid, "Mira Walker laughs.")
Eq(Records()[old + 4].kind, "laugh", "a close friend who joins in shares the laugh")
mock.now = mock.now + 60
local new = Copy(when + 125)
for _, words in ipairs({
    "Mira Walker saluted me, and I saluted back.", "I shared a hug with Mira Walker.",
    "I traded high fives with Mira Walker.", "I laughed with Mira Walker.",
}) do
    Check(new:find(words, 1, true), "Copy includes " .. words)
end

Section("a note added after settlement keeps the speakable scene together")
mock.now = start + 8 * T.DAY
ns.SharedDrinks.Save(j, mira.guid, {}, Where())
local receipts = Journey.List(j, "sharedDrinks")
local settledDrink = receipts[#receipts]
local at = mock.now + 30
mock.now = at
Emote(me, "You dance with Mira Walker.")
Emote(mira.guid, "Mira Walker dances with you.")
j.sittings = ns.Sittings.Lines({ { from = settledDrink.t, to = at + 60, id = ns.NewJourneyID() } })
Journey.Touch()
mock.now = at + 60 + ns.Sittings.GAP + 160
Diary.BookText.Settle(mock.now)
local danceWords = "We danced again afterwards."
Check(Copy(at):find(danceWords, 1, true), "the joined scene reached the settled diary")
local ref = { ref = "shared_drink:" .. settledDrink.diaryRecordID, at = settledDrink.t,
    mapID = settledDrink.mapID }
Check(Memories.SetEncounterNote(me, ref, "Rain on the roof."), "attach words to the archived drink")
local reread = Copy(at)
Check(reread:find("I had a drink with Mira Walker in Valley of Strength. " .. danceWords, 1, true)
    and reread:find("Your note\nRain on the roof.", 1, true),
    "a later note remains alongside the complete scene in Copy: " .. reread)

Section("two returned gestures can read as one exchange")
local tamsin = F.Like(F.STRANGER, { guid = "Player-4600-00000020", name = { "Tamsin", "Vale" } })
local greetingAt = start + 9 * T.DAY
mock.now = greetingAt
mock.SetUnit("target", tamsin)
Emote(me, "You wave at Tamsin Vale.")
mock.now = greetingAt + 2
Emote(tamsin.guid, "Tamsin Vale waves at you.")
local greeting = Records()[#Records()]
mock.now = greetingAt + 8
Emote(me, "You bow before Tamsin Vale.")
mock.now = greetingAt + 10
Emote(tamsin.guid, "Tamsin Vale bows before you.")
local bow = Records()[#Records()]
mock.now = greetingAt + 70
local exchanged = "I waved to Tamsin Vale, who waved back. Then we bowed to each other."
local greetingCopy = Copy(greetingAt + 2)
Check(greetingCopy:find(exchanged, 1, true), "the two confirmed returns name the same person once: " .. greetingCopy)

local bowAt = bow.yourAt
bow.yourAt = greeting.t - 1
Journey.Touch()
local overlapping = Copy(greetingAt + 2)
Check(overlapping:find("I bowed to Tamsin Vale, who bowed in return.", 1, true)
    and not overlapping:find("Then we bowed", 1, true),
    "an overlapping cue cannot be described as starting afterwards: " .. overlapping)
bow.yourAt = bowAt
Journey.Touch()

Check(Memories.SetEncounterNote(me, { ref = "shared_play:" .. greeting.diaryRecordID, at = greeting.t, mapID = greeting.mapID },
    "My gloves were still damp."), "a note can be placed with the first return")
local notedGreeting = Copy(greetingAt + 2)
Check(notedGreeting:find("Your note\nMy gloves were still damp.\n\nI bowed to Tamsin Vale, who bowed in return.", 1, true),
    "the note keeps the two gestures readable on their own: " .. notedGreeting)
Check(bow.directed and bow.t > greeting.t, "the fixture records both returns in order")

Section("the diary tells a gesture with the action it followed")
local fixtures = dofile("tests/fixtures/WriterReadings.lua")
local function Reading(case)
    return fixtures.ActivityScene(".", mock, "gesture", case)
end
local favor = Reading("favor")
Check(favor.main:find("I gave Mira Reed Unending Breath. They thanked me afterwards.", 1, true),
    "the spell and thanks share the same scene: " .. favor.main)
local gift = Reading("gift")
Check(gift.main:find("I gave Starfire Wand to Mira Reed. They thanked me afterwards.", 1, true),
    "a confirmed gift can also lead into thanks: " .. gift.main)
local returnBow = Reading("bow")
Check(returnBow.main:find("I gave Mira Reed Unending Breath. They bowed to me, and I bowed in return.", 1, true),
    "a returned bow also follows a nearby favour without assigning a motive: " .. returnBow.main)
for _, case in ipairs({ "alone", "unrelated", "separate", "note" }) do
    local reading = Reading(case)
    Check(reading.main:find("Mira Reed thanked me.", 1, true) and not reading.main:find("thanked me afterwards", 1, true),
        "gratitude stands on its own for " .. case .. ": " .. reading.main)
end
local repaired = Reading("settled")
Check(repaired.settled:find("I gave Mira Reed Unending Breath. They thanked me afterwards.", 1, true)
    and repaired.corrected:find("I gave Mira Reed Water Breathing. They thanked me afterwards.", 1, true),
    "factual repair updates the favour in the settled scene: " .. repaired.corrected)
Check(repaired.removedAid:find("Mira Reed thanked me.", 1, true) and not repaired.removedAid:find("Breathing", 1, true),
    "removing the favour leaves the independently observed gesture: " .. repaired.removedAid)

Section("Details remember who performed a gesture and who it was aimed at")
local observed = fixtures.ActivityScene(".", mock, "observedGesture", "nearby")
local details = observed.expanded
local greetingAt = details:find("Mira Reed waved to Alder Moss.", 1, true)
local pointingAt = details:find("I pointed at Alder Moss.", 1, true)
local flexAt = details:find("Alder Moss flexes. Oooooh so strong!", 1, true)
Check(greetingAt and pointingAt and flexAt and greetingAt < pointingAt and pointingAt < flexAt,
    "third-party, outgoing and other built-in gestures stay readable in order: " .. details)
Eq(observed.linkedTarget, 3, "the named player can find the gestures involving them in their history")
local localised = fixtures.ActivityScene(".", mock, "observedGesture", "localised")
Check(localised.expanded:find("Mira Reed fait une révérence. (Towards Alder Moss)", 1, true),
    "the readable native target works without English gesture wording: " .. localised.expanded)
local contrast = fixtures.ActivityScene(".", mock, "observedGesture", "contrast")
Check(contrast.expanded:find("Mira Reed laughed.", 1, true) and not contrast.expanded:find("Towards", 1, true)
    and not contrast.expanded:find("bowed", 1, true) and not contrast.expanded:find("waved", 1, true),
    "untargeted, restricted and custom lines do not acquire a target or a verified action: " .. contrast.expanded)
local unlinked = fixtures.ActivityScene(".", mock, "observedGesture", "unlinked")
Eq(unlinked.wrongTarget, 0, "a readable surname prevents linking a gesture to another player with the same first name")
Check(unlinked.settledDetails:find("Mira Reed waved to Alder Moss.", 1, true)
    and not unlinked.forgottenDetails:find("Alder Moss", 1, true)
    and unlinked.forgottenDetails:find("Mira Reed laughed.", 1, true),
    "forgetting an unresolved named target removes both ways the name appeared, including settled Details")
Check(unlinked.forgottenDetails:find("Mira Reed cheered.", 1, true),
    "forgetting a character called Cheers leaves other characters' cheering intact")
