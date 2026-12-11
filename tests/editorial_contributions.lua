local T = ...
local mock, Check = T.mock, T.Check
local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local F = dofile("tests/fixtures.lua")
local ns = T.Boot()
local owner = ns.ownGUID
local first = ns.DayStart(mock.now) + T.DAY + 9 * 3600
local where = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
mock.mapNames[where.mapID] = where.zone
mock.now = first
local journey = ns.Journey.Begin(owner, first, 20, where.mapID)

local function Stop(day)
    mock.now = day
    local stop = { kind = "stop", from = day, to = day + 600, seconds = 600, mapID = where.mapID,
        subZone = where.subZone, x = where.x, y = where.y, r = 20, levelFrom = 20, levelTo = 20,
        diaryRecordID = ns.Journey.NewID(journey) }
    journey.segments[#journey.segments + 1] = stop
    local sittings = ns.Sittings.List(journey)
    sittings[#sittings + 1] = { from = day, to = stop.to }
    journey.sittings = ns.Sittings.Lines(sittings)
    ns.Journey.RecordRevision(journey, stop, "segments")
end

local function Read(day, label, expected)
    ns.Journey.Touch()
    local main, page = Copy(ns, day, false)
    local details = Copy(ns, day, true)
    if os.getenv("AD_EDITORIAL_SAMPLE") then
        print(label .. "\nMAIN\n" .. main .. "\nEXPANDED\n" .. details)
    end
    if expected then Check(main:find(expected, 1, true), label .. " keeps the supported wording\n" .. main) end
    return main, details, page
end

local function HandIn(at, id, title, npc, name)
    mock.now = at
    return ns.Journey.Append(journey, "questEpisodes", { t = at, questID = id, cycle = id, state = "turnedIn",
        title = title, subZone = where.subZone, handInNpcID = npc, handInNpcName = name }, where)
end

T.Section("same stop errands with distinct recipients")
Stop(first)
local samples = HandIn(first + 20, 99001, "River Samples", 9901, "Herbalist Nera")
HandIn(first + 340, 99002, "Ridge Supplies", 9902, "Quartermaster Venn")
mock.now = first + 601
local _, errands, page = Read(first, "RECIPIENTS",
    "I handed in “River Samples” to Herbalist Nera and handed in “Ridge Supplies” to Quartermaster Venn.")
Check(errands:find("River Samples", 1, true) and errands:find("Ridge Supplies", 1, true),
    "expanded Copy keeps both quest titles")
local errandsKey = ns.JourneyDays.OutingRef(page.recap.entries[page.open].outings[page.piece])

T.Section("crowded readings compose selected hand-ins")
for i = 1, 7 do
    Check(ns.JournalMemories.SetEncounterNote(owner, { ref = "route-note-" .. i, at = first + 360 + i * 20 },
        "Path marker " .. i .. " | Keep this."), "keep the player's wording in the crowded reading")
end
HandIn(first + 580, 99009, "A Routine Receipt")
mock.now = first + 601
local busy, busyDetails = Read(first, "BUSY RECIPIENTS",
    "I handed in “River Samples” to Herbalist Nera and handed in “Ridge Supplies” to Quartermaster Venn.")
Check(not busy:find("A Routine Receipt", 1, true) and busyDetails:find("A Routine Receipt", 1, true),
    "composition leaves the extra receipt in Details")
Check(busy:find("Path marker 7 | Keep this.", 1, true), "the authored note remains verbatim")

T.Section("exact trade receipts and wear across dates")
local unpaidDay, paidDay, differentDay = first + T.DAY, first + 2 * T.DAY, first + 3 * T.DAY
local trader = F.Player{ guid = "Player-4707-00000927", "Mira", "Emberbrook", fullName = true,
    class = "MAGE", race = "Human", sex = 3, level = 20, faction = "Alliance" }
mock.SetUnit("party1", trader)
ns.Characters.ObserveUnit("party1")
local function Trade(day, serial, name, paid, mismatch)
    local item = "|Hitem:" .. (99100 + serial) .. "|h[" .. name .. "]|h"
    local copy = "Item-1-0-B00" .. serial
    mock.now = day - 12 * 3600
    local receipt = ns.Interactions.Add(trader.guid, "trade", { time = mock.now, where = where,
        context = { tradeId = serial, moneyGiven = paid, given = {},
            received = { { link = item, count = 1, itemGUID = mismatch and copy .. "F" or copy } } } })
    mock.now = day + 30
    ns.Journey.Append(journey, "upgrades", { t = mock.now, link = item, itemGUID = copy, from = "trade",
        tradeId = serial, guid = trader.guid, key = ns.Upgrades.Key(item) }, where)
    return receipt
end
Stop(unpaidDay)
local receipt = Trade(unpaidDay, 1, "Emberwood Staff", 0)
mock.now = unpaidDay + 601
local _, equipment = Read(unpaidDay, "UNPAID RECEIPT", "I equipped Emberwood Staff, which I’d received from Mira")
Check(equipment:find("I received Emberwood Staff from Mira Emberbrook on "
    .. ns.UI.Format.DayMonth(receipt.time, unpaidDay), 1, true), "expanded Copy retains the dated receipt")
Stop(paidDay)
Trade(paidDay, 2, "Wayfarer Boots", 250)
mock.now = paidDay + 601
Read(paidDay, "PAID EXCHANGE", "I equipped Wayfarer Boots from my trade with Mira")
Stop(differentDay)
Trade(differentDay, 3, "Copper Buckler", 0, true)
mock.now = differentDay + 601
local contrast = Read(differentDay, "DIFFERENT COPY", "I put on Copper Buckler.")
Check(not contrast:find("Mira", 1, true), "a different copy cannot inherit provenance")

T.Section("missing requirements in a dated reading")
local missingDay = differentDay + T.DAY
Stop(missingDay)
mock.now = missingDay + 35
ns.Journey.Append(journey, "questObjectiveObservations", { t = mock.now, questID = 99003, cycle = 99003,
    title = "Supplies for the Crossing", lastObjective = "Vial of Oil", lastObjectiveCount = 3 }, where)
mock.now = missingDay + 601
Read(missingDay, "MISSING ITEM", "I still needed three Vials of Oil for “Supplies for the Crossing”.")
local nextDay = missingDay + T.DAY
Stop(nextDay)
HandIn(nextDay + 35, 99003, "Supplies for the Crossing")
mock.now = nextDay + 601
Read(missingDay, "MISSING ITEM AFTER NEXT DATE", "I still needed three Vials of Oil for “Supplies for the Crossing”.")
local _, laterDetails = Read(nextDay, "LATER HAND-IN")
Check(laterDetails:find("I turned in “Supplies for the Crossing”", 1, true), "the later result stays on its own date")

local sameDay = nextDay + T.DAY
Stop(sameDay)
HandIn(sameDay + 20, 99007, "The Empty Crate", 9901, "Herbalist Nera")
HandIn(sameDay + 340, 99008, "A Sack of Seeds", 9901, "Herbalist Nera")
mock.now = sameDay + 601
Read(sameDay, "ONE RECIPIENT", "I handed in “The Empty Crate” and “A Sack of Seeds” to Herbalist Nera.")

T.Section("settled repair preserves independent actions")
mock.now = sameDay + 600 + ns.Sittings.GAP + 120
ns.UI.YourDiary.BookText.Settle(mock.now)
Check(ns.PublishedBook.Get(owner, errandsKey), "the outing settled")
Read(first, "SETTLED RECIPIENTS", "I handed in “River Samples” to Herbalist Nera and handed in “Ridge Supplies” to Quartermaster Venn.")
samples.handInNpcName = "Herbalist Nella"
ns.Journey.Revise(journey, "questEpisodes", samples)
local corrected = Read(first, "CORRECTED RECIPIENT", "I handed in “River Samples” to Herbalist Nella and handed in “Ridge Supplies” to Quartermaster Venn.")
Check(not corrected:find("Herbalist Nera", 1, true), "the corrected recipient replaces the original wording")
ns.PublishedBook.InvalidateSource(owner, assert(ns.History.RefFor(owner, samples)), true)
local repaired = Read(first, "AFTER HAND-IN ERASURE", "I handed in “Ridge Supplies” to Quartermaster Venn.")
Check(not repaired:find("Herbalist Nera", 1, true), "the erased recipient leaves the passage")
local receiptRef = assert(ns.History.RefFor(owner, receipt))
Read(unpaidDay, "SETTLED EQUIPMENT", "I equipped Emberwood Staff, which I’d received from Mira")
ns.PublishedBook.InvalidateSource(owner, receiptRef, true)
local wear, wearDetails = Read(unpaidDay, "AFTER TRADE ERASURE", "I put on Emberwood Staff.")
Check(not wear:find("Mira", 1, true) and not wearDetails:find("Mira", 1, true), "the erased counterpart leaves Copy")

T.Section("crowded dates keep exact experience dependencies")
local Text = ns.UI.JourneyText
local function Scene(at, priority, properties, claim)
    local beat = properties or {}
    beat.at, beat.priority = at, priority
    return { startAt = at, endAt = at, beat = beat, group = { beat }, claims = claim and { claim } or nil }
end
local function Claim(predicate, at, source, fields, arguments)
    source.fields = fields
    return Text.Narrative.Claim(predicate, "fixture", at, "", { source }, arguments)
end
local function Pacing(important, at)
    local paragraphs, fillers = {}, {}
    for i = 1, 8 do
        local filler = Scene(at + i, 65)
        paragraphs[i], fillers[i] = filler, filler
    end
    for _, paragraph in ipairs(important) do paragraphs[#paragraphs + 1] = paragraph end
    table.sort(paragraphs, function(a, b) return a.startAt < b.startAt end)
    local phase = { from = at, to = at + 600 }
    return Text.PlanDatedScenes({ phase }, { [phase] = { lineEvidence = paragraphs } }, owner,
        ns.Sittings.List(journey), function() return false end, function() return false end).displaced, fillers
end
local death = { id = 207, t = first + 40 }
local fall = Scene(death.t, 30, { incidental = true },
    Claim("death.killed", death.t, { record = death }, { "id", "t" }, { death = death.id }))
local other = { id = 208, t = first + 50 }
local unrelated = Scene(other.t, 30, { incidental = true },
    Claim("death.environment", other.t, { record = other }, { "id", "t" }, { death = other.id }))
local function Recovery(ref)
    return Scene(first + 90, 90, nil, Claim("quest.finished-after-recovery", first + 90, { ref = ref },
        { "id", "t", "aliveAt" }, { death = death.id, quest = 99003, cycle = 99003 }))
end
local recovered = Recovery(ns.History.Ref(death, "deathHistory"))
local plan = Pacing({ fall, unrelated, recovered }, first)
Check(not plan[fall] and not plan[recovered] and plan[unrelated],
    "the explicit death ref matches the corresponding in-memory death record and preserves it with the recovery")
local mismatched = Recovery(ns.History.Ref(other, "deathHistory"))
plan = Pacing({ fall, unrelated, mismatched }, first)
Check(plan[fall] and plan[unrelated] and not plan[mismatched], "a mismatched source does not promote either death")

local function Errand(id, at)
    local progress = { t = at, questID = id, cycle = id }
    local pickup = Scene(at, 72, { questItem = progress }, Claim("quest.objectives-met", at, { record = progress },
        { "questID", "cycle", "t" }, { quest = id, cycle = id, item = id }))
    local ending = Scene(at + 30, 48, { endsQuestWork = progress, followsQuestItem = progress },
        Claim("quest.turned-in", at + 30, { record = { questID = id, cycle = id } },
            { "questID", "cycle" }, { quest = id, cycle = id }))
    return pickup, ending
end
local collected, handedIn = Errand(99004, first + 100)
local more, returned = Errand(99005, first + 180)
local fillers
plan, fillers = Pacing({ collected, handedIn, more, returned }, first)
Check(not plan[collected] and not plan[handedIn] and not plan[more] and not plan[returned],
    "both bound collection and return pairs stay together within the crowded scene budget")
local kept = 0
for _, paragraph in ipairs(fillers) do if not plan[paragraph] then kept = kept + 1 end end
T.Eq(kept, 2, "both pairs count against the automatic foreground budget")
