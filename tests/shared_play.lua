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
Check(afterDrink:find("I danced with Mira Walker again after our drink.", 1, true),
    "the earlier dance and the nearby drink both reach the story")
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
Check(ns.Diary.Add(mira.guid, { quiet = true, tags = { "friend" } }), "keep this companion as a friend")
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
