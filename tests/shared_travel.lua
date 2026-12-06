local T = ...
local mock, F, Section, Check, Eq = T.mock, T.F, T.Section, T.Check, T.Eq
local ns = T.Boot(true)
local Journey = ns.Journey
local alda = F.Like(F.FRIEND, { name = { "Alda", "Reed" } })
local mira = F.Like(F.STRANGER, { name = { "Mira", "Walker" } })
local passer = F.Like(F.PUG, { name = { "Aster", "Pine" } })
local onTaxi, close = {}, {}

_G.UnitOnTaxi = function(unit)
    if unit == "player" then return mock.onTaxi end
    return onTaxi[unit]
end
_G.UnitDistanceSquared = function(unit) return close[unit], close[unit] ~= nil end
_G.GetUnitSpeed = function() return 0 end
_G.IsPlayerMoving = function() return false end
mock.SetUnit("party1", alda)
mock.SetUnit("party2", mira)
mock.SetUnit("target", alda)
mock.SetUnit("nameplate1", passer)
mock.groupSize = 3
mock.mapNames[1444], mock.mapNames[1437] = "Feralas", "Wetlands"

local function At(map, x, y, worldX, gap)
    mock.now = mock.now + (gap or Journey.T.tick)
    mock.mapID = map
    mock.position = map and { x = x, y = y } or nil
    mock.world = map and { x = worldX, y = 0, inst = 1 } or nil
    ns._test.JourneyTick()
end

local function Records() return Journey.List(Journey.Mine(), "sharedTravel") end
local function Land() mock.onTaxi = false; At(1437, .3, .4, 1000) end

Section("flight-path company requires sustained nearby flight")
At(1444, .310, .395, 0)
onTaxi.party1, onTaxi.party2, onTaxi.nameplate1 = true, true, true
close.party1, close.party2, close.target, close.nameplate1 = 900, 10000, 900, 225
mock.onTaxi = true
At(nil)
close.nameplate1 = 10000
At(nil)
At(nil)
At(nil)
Eq(#Records(), 0, "the shared flight is still in progress")
Land()
Eq(#Records(), 1, "only a sustained nearby rider is credited, once across duplicate unit tokens")
local flight = Records()[1]
Check(flight and flight.kind == "flight" and flight.guid == alda.guid and flight.t == mock.now,
    "the ride keeps the companion GUID and is dated at the player's landing")
local row = (ns.Interactions.For(alda.guid) or {})[1]
Check(not flight.mapID and row and not row.mapID, "the companion is not placed at the player's landing")
Check(flight and flight.seenFrom < flight.seenTo and flight.seenTo < flight.t,
    "in-flight evidence is distinct from the landing")
Eq(#(ns.Interactions.For(mira.guid) or {}), 0, "party membership without range is insufficient")
Eq(#(ns.Interactions.For(passer.guid) or {}), 0, "a momentary fly-by is insufficient")

Section("interrupted evidence cannot be joined across a gap or unreadable taxi state")
mock.onTaxi = true
At(nil)
At(nil)
onTaxi.party1 = mock.secret(true)
onTaxi.target = mock.secret(true)
At(nil)
onTaxi.party1, onTaxi.target = true, true
At(nil, nil, nil, nil, 20)
At(nil)
Land()
Eq(#Records(), 1, "a secret reading and a sampling gap break the interval")

Section("a ferry must move with the companion nearby and reach its linked pier")
onTaxi = {}
close.party1, close.target, close.party2 = 36, 36, 10000
At(1444, .310, .395, 0)
At(1444, .319, .395, 45)
At(1444, .328, .395, 90)
At(1444, .345, .395, 175)
At(1444, .358, .395, 240)
for _ = 1, 8 do At(1444, .358, .395, 240) end
Eq(#Records(), 1, "carried movement without a confirmed crossing keeps no shared ferry")

At(1444, .310, .395, 0)
close.nameplate1 = 9
for i = 1, 6 do
    if i == 2 then close.nameplate1 = 2500 end
    At(1444, .310 + .020 * i, .395 + .005 * i, 100 * i)
end
At(1444, .431, .428, 605)
Eq(#Records(), 1, "the ferry is still awaiting a confirmed landing")
At(1444, .431, .428, 605)
Eq(#Records(), 2, "the nearby companion is credited on the ferry")
local boat = Records()[2]
Check(boat and boat.kind == "boat" and boat.guid == alda.guid and boat.t == mock.now - Journey.T.tick,
    "the crossing is dated at the player's first observed landing")
Eq(#(ns.Interactions.For(passer.guid) or {}), 0, "a bystander near the pier is not credited")

Section("the diary and People read the same travel evidence")
local facts = ns.History.Query(ns.ownGUID, { domain = "sharedTravel",
    subject = { kind = "person", id = alda.guid }, checkpoint = false })
Eq(#facts.rows, 2, "both records are available through the person history")
Check(ns.Diary.Add(alda.guid, { quiet = true }), "keep the person's timeline")
local passages = {}
for _, item in ipairs(ns.Timeline.For(alda.guid)) do
    local story = ns.UI.StoryText.For(item, alda.guid)
    if story then passages[story.passage] = true end
end
Check(passages["For part of the flight, I had Alda Reed for company."], "Together Diary records the company without guessing its duration")
Check(passages["I shared part of the ferry crossing with Alda Reed."], "Together Diary reads the ferry")

Section("one flight with several companions is told once through Outing Copy")
mock.now = ns.DayStart(mock.now) + T.DAY + 3600
At(1444, .310, .395, 0)
mock.onTaxi = true
onTaxi.party1, onTaxi.party2 = true, true
close.party1, close.party2 = 900, 1600
At(nil)
At(nil)
At(nil)
mock.onTaxi = mock.secret(true)
At(1444, .330, .410, 100)
Eq(#Records(), 2, "unreadable local taxi status cannot mark a landing")
Land()
Eq(#Records(), 4, "the same flight keeps a fact for each companion")
local first, second = Records()[3], Records()[4]
Eq(first.diaryRecordID, second.gathering, "the two facts belong to the same flight")

local show = StaticPopup_Show
_G.StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = { SetMultiLine = function() end, SetFocus = function() end,
        HighlightText = function() end, SetText = function(self, value) self.text = value end }
    return dialog
end
mock.now = mock.now + 60
local Diary = ns.UI.YourDiary
ns.UI.ShowJournal(nil, "journey")
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(flight.t), "open the dated flight with one companion")
do
    local page = ns.UI.JourneyPage()
    assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
    local words = mock.popups[#mock.popups].EditBox.text
    Check(words:find("I flew to Wetlands, with Alda Reed alongside me for part of the way.", 1, true),
        "Copy records the company without guessing its duration: " .. words)
end
Check(Diary.OpenOutingAt(first.t), "open the dated flight with several companions")
local page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
local words = mock.popups[#mock.popups].EditBox.text
local shared = "I flew to Wetlands, with Alda Reed and Mira Walker alongside me for part of the way."
local _, lineEnd = words:find(shared, 1, true)
Check(lineEnd and not words:find(shared, lineEnd + 1, true), "Copy tells the shared flight once: " .. words)
local flightNote = { ref = "shared_travel:" .. first.diaryRecordID, at = first.t }
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, flightNote, "I was glad of the company."),
    "an authored note can anchor to the company on that flight")
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(first.t), "open the annotated flight")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("For part of the flight, I had Alda Reed and Mira Walker for company.\n\nYour note\nI was glad of the company.", 1, true)
    and not words:find(shared, 1, true), "the company stays separately readable with its note: " .. words)
ns.JournalMemories.SetEncounterNote(ns.ownGUID, flightNote, "")

Section("turning off route capture drops uncommitted companionship")
At(1444, .310, .395, 0)
mock.onTaxi = true
At(nil)
At(nil)
At(nil)
ns.JourneyCapture.SetEnabled(false)
ns.JourneyCapture.SetEnabled(true)
Land()
Eq(#Records(), 4, "a trip stopped before landing keeps no shared travel")

Section("following a player requires real movement with that same player nearby")
mock.now = ns.DayStart(mock.now) + T.DAY + 3600
onTaxi, close = {}, { party1 = 36, party2 = 49, target = 36 }
local function Ground(x, elapsed) At(1437, .3 + x / 5000, .4, x, elapsed) end
Ground(0)
mock.fire("AUTOFOLLOW_BEGIN", "Unseen Person")
Ground(20)
Ground(40)
Ground(70)
mock.fire("AUTOFOLLOW_END")
Eq(#Records(), 4, "a party nearby does not identify an unknown follow target")

mock.fire("AUTOFOLLOW_BEGIN", "Alda")
Ground(100)
Ground(130)
Ground(160)
mock.fire("AUTOFOLLOW_END")
Eq(#Records(), 4, "a first name cannot be credited to a different full name")

mock.SetUnit("party2", F.Like(mira, { name = { "Alda", "Reed" } }))
mock.fire("AUTOFOLLOW_BEGIN", "Alda Reed")
Ground(190)
Ground(220)
Ground(250)
mock.fire("AUTOFOLLOW_END")
mock.SetUnit("party2", mira)
Eq(#Records(), 4, "an ambiguous name cannot identify the guide")

mock.fire("AUTOFOLLOW_BEGIN", "Alda Reed")
Ground(280)
mock.fire("AUTOFOLLOW_END")
Ground(310)
Ground(340)
Ground(370)
Eq(#Records(), 4, "a follow ended before confirmation does not credit later movement")

mock.fire("AUTOFOLLOW_BEGIN", "Alda Reed")
Ground(370)
Ground(370)
Ground(370)
Eq(#Records(), 4, "standing still on follow does not count")
Ground(670)
Ground(670)
Ground(670)
Eq(#Records(), 4, "a position jump does not count as travelling")
close.party1, close.target = 3600, 3600
Ground(700)
Ground(730)
Eq(#Records(), 4, "moving without the guide nearby does not count")

close.party1 = 64
mock.SetUnit("target", mira)
Ground(760)
Ground(790)
Ground(820)
Eq(#Records(), 5, "sustained movement with the followed player makes one memory")
local followed = Records()[5]
Check(followed.kind == "follow" and followed.guid == alda.guid and followed.seenFrom < followed.seenTo,
    "the record keeps the original guide and evidence interval after retargeting")
Ground(850)
mock.fire("AUTOFOLLOW_END")
Ground(880)
Eq(#Records(), 5, "a continuous follow is told once and ends on the client event")

mock.now = mock.now + 60
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(followed.t), "open the outing with the followed stretch")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("I followed Alda Reed for a stretch.", 1, true), "Copy credits the followed player")

Section("different stretches of a flight keep both names without implying shared company")
local segment
ns.On("SD_TRANSPORT_FINISHED", function(_, _, kind, _, _, trip)
    if kind == "flight" then segment = trip end
end)
mock.now = ns.DayStart(mock.now) + T.DAY + 3600
At(1444, .310, .395, 0)
mock.onTaxi = true
onTaxi = { party1 = true, party2 = true }
close = { party1 = 10000, party2 = 900 }
for _ = 1, 3 do At(nil) end
close = { party1 = 900, party2 = 10000 }
for _ = 1, 3 do At(nil) end
Land()
Eq(#Records(), 7, "the travellers are recorded on the same flight")
local early, late = Records()[6], Records()[7]
Check(early.seenTo < late.seenFrom or late.seenTo < early.seenFrom, "their observed flight windows do not overlap")
Check(segment and segment.to == early.t, "the landings match the recorded flight and sightings")
mock.mapNames[1426] = "Dun Morogh"
Journey.Append(Journey.Mine(), ns.OutingAtmosphere.weatherList, {
    kind = "snow", condition = "heavy-snow", t = segment.from + 1, flightID = segment.diaryRecordID,
}, { mapID = 1426, x = .5, y = .5 })
mock.now = mock.now + 60
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early.t), "the separate sightings have a dated outing")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
local flightSentence = "On the flight to Wetlands, I saw Mira Walker, then Alda Reed."
local weatherSentence = "I saw heavy snow in Dun Morogh along the way."
Check(words:find(flightSentence .. " " .. weatherSentence, 1, true),
    "Copy tells the separate sightings and weather in the same paragraph: " .. words)

local function TravelRow(sentence)
    for index, item in ipairs(page.items) do
        if item.text and item.text:find(sentence, 1, true) then
            page.entries:Reveal(index)
            return page.entries:RowOf(index), item
        end
    end
end

local function CheckFlightLinks()
    local travelRow, item = TravelRow(flightSentence .. " " .. weatherSentence)
    Check(travelRow, "the ordered flight is visible in the dated reader")
    local ink = travelRow.text:GetText()
    Check(ink:find("|Hsdperson:" .. mira.guid .. "|h", 1, true), "Mira's flight sighting is linked")
    Check(ink:find("|Hsdperson:" .. alda.guid .. "|h", 1, true), "Alda's flight sighting is linked")
    Eq(item.text, ns.UI.JourneyText.Written(ink), "links keep the original visible wording")
    return travelRow, item
end

local travelRow, item = CheckFlightLinks()
travelRow.scripts.OnHyperlinkClick(travelRow, "sdperson:" .. mira.guid)
Eq(ns.UI.Journal.glimpse, mira.guid, "mouse opens the sighted stranger's glimpse")
Check(Diary.ReturnFromPerson(), "return to the flight from the glimpse")
travelRow, item = CheckFlightLinks()
travelRow.scripts.OnHyperlinkClick(travelRow, "sdperson:" .. alda.guid)
Eq(ns.UI.Journal.selected, alda.guid, "mouse opens the saved traveller's People page")
Check(Diary.ReturnFromPerson(), "return to the flight from the People page")

do
    local Pad, journal = ns.UI.Pad, ns.UI.JournalFrame()
    mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
    mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
    Pad.Opened(journal)
    local catcher = Pad.Catcher(journal)
    local function Press(key) mock.PadPress(catcher, key, true); mock.PadPress(catcher, key, false) end
    local focus = Pad.Scope("yourdiary").focus
    Check(focus:Focus(item.readKey, "left"), "the controller can focus the flight passage")
    Press("PAD1")
    Check(Pad.Menu.IsOpen(), "A offers both linked names")
    Press("PAD1")
    Eq(ns.UI.Journal.glimpse, mira.guid, "the first controller choice opens the first sighting's glimpse")
    Press("PAD2")
    Eq(ns.UI.JournalView(), "journey", "controller Back returns to the flight")
    mock.pad.ui = false
    mock.fire("GAME_PAD_ACTIVE_CHANGED", false)
end

local outside = early.seenFrom < late.seenFrom and early or late
local seenFrom = outside.seenFrom
outside.seenFrom = flight.seenFrom
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early.t), "open the flight whose company lacks a matching interval")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("I flew to Wetlands. " .. weatherSentence .. "\n\nI saw Alda Reed and Mira Walker during the flight.", 1, true),
    "an observation outside that flight cannot borrow its destination: " .. words)
outside.seenFrom = seenFrom

local following = outside == early and late or early
local followingFrom = following.seenFrom
following.seenFrom = outside.seenTo
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early.t), "open the flight with sightings whose windows touch")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("On the flight to Wetlands, I saw Alda Reed and Mira Walker.", 1, true),
    "sightings sharing a timestamp keep their neutral wording: " .. words)
local entry = page.recap.entries[page.open]
local text = ns.UI.JourneyText
local reading = text.OutingStory(entry, mock.now, {}, text.PlanOuting(entry, Journey.Mine()))
local sightings
for _, claim in ipairs(reading.lineEvidence[1].claims) do
    if claim.predicate == "social.travel-sightings" then sightings = claim; break end
end
Eq(sightings and sightings.form, "observed-travel-sightings", "the neutral line claims only the two sightings")
following.seenFrom = followingFrom

outside.seenFrom = 0 / 0
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early.t), "open the flight whose first sample time is malformed")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("I saw Alda Reed and Mira Walker during the flight.", 1, true),
    "an invalid observation time cannot establish an ordered or shared stretch: " .. words)
outside.seenFrom = seenFrom

Section("a ferry account can say in what order I saw people")
Check(ns.Diary.Add(mira.guid, { quiet = true }), "the second traveller also has a saved People page")
local journey = Journey.Mine()
local sailed = ns.DayStart(mock.now) + T.DAY + 3600
local landed = sailed + 90
mock.now = landed + 60
journey.segments[#journey.segments + 1] = { kind = "boat", from = sailed, to = landed,
    mapID1 = 1444, mapID2 = 1437, levelFrom = 10, levelTo = 10 }
journey.sittings = ns.Sittings.Lines({ { from = sailed, to = landed } })
ns.SharedTravel.Save(journey, "boat", landed, {
    [mira.guid] = { firstAt = sailed + 20, lastAt = sailed + 30 },
    [alda.guid] = { firstAt = sailed + 60, lastAt = sailed + 75 },
})
Journey.Touch()
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(landed), "the witnessed crossing has a dated account")
page = ns.UI.JourneyPage()
assert(Diary.OutingCopyItem(page, page.recap.entries[page.open])).action()
words = mock.popups[#mock.popups].EditBox.text
Check(words:find("On the ferry to Wetlands, I saw Mira Walker, then Alda Reed.", 1, true),
    "the crossing tells the observed order without putting both people together: " .. words)
local ferryRow = TravelRow("On the ferry to Wetlands, I saw Mira Walker, then Alda Reed.")
Check(ferryRow and ferryRow.text:GetText():find("|Hsdperson:" .. mira.guid .. "|h", 1, true),
    "the ferry account links the recorded sighting too")

Section("a settled travel paragraph still links its recorded travellers")
journey.sittings = ns.Sittings.Lines({ { from = segment.from - 5, to = segment.to }, { from = sailed, to = landed } })
Journey.Touch()
Diary.BookText.Settle(mock.now)
ns.UI.RefreshJourneyPage(false)
Check(Diary.OpenOutingAt(early.t), "reopen the settled flight")
page = ns.UI.JourneyPage()
local _, settled = CheckFlightLinks()
Check(settled.publishedBlock and not settled.publishedBlock.claimsComplete,
    "the visible links resolve from the support of an incomplete settled block")
