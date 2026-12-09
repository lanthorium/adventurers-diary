local T = ...
local mock, Check, Eq = T.mock, T.Check, T.Eq
local Copy = dofile("tests/fixtures/WetlandsCopy.lua").Copy
local ns = T.Boot()
local owner = ns.ownGUID
local at = ns.DayStart(mock.now) + T.DAY + 9 * 3600
local where = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
mock.mapNames[where.mapID] = where.zone
mock.now = at
local journey = ns.Journey.Begin(owner, at, 11, where.mapID)

local function Stop(start, level)
    mock.now = start
    local stop = { kind = "stop", from = start, to = start + 600, seconds = 600, mapID = where.mapID,
        subZone = where.subZone, x = where.x, y = where.y, r = 20, levelFrom = level, levelTo = level + 1,
        diaryRecordID = ns.Journey.NewID(journey) }
    journey.segments[#journey.segments + 1] = stop
    local sittings = ns.Sittings.List(journey)
    sittings[#sittings + 1] = { from = start, to = stop.to }
    journey.sittings = ns.Sittings.Lines(sittings)
    ns.Journey.RecordRevision(journey, stop, "segments")
end

local function Craft(start, name, item, recipe, skill, profession)
    mock.now = start + 125
    return ns.Journey.Append(journey, "workmanship", {
        t = start + 120, endedAt = mock.now, kind = "craft", name = name,
        itemID = item, recipeID = recipe, quantity = 2, crafts = 2, explicitBatch = true,
        skillLine = skill, profession = profession, subZone = where.subZone, zone = where.zone,
    }, where)
end

local function Finish(start, level)
    mock.now = start + 180
    ns.Journey.Level(journey, level, mock.now, where)
    mock.now = start + 601
    ns.Journey.Touch()
end

local function Contains(text, words, message)
    Check(text:find(words, 1, true), message .. "\n" .. text)
end

Stop(at, 11)
mock.now = at + 63
local harvest = ns.Journey.Append(journey, "gathering", {
    t = at + 60, gatheredAt = mock.now, skill = "mining", outcome = "gathered", subject = "Copper Vein",
    site = 1, subZone = where.subZone, zone = where.zone,
    yield = { { itemID = 2770, name = "Copper Ore", count = 2 } },
}, where)
local craft = Craft(at, "Rough Sharpening Stone", 2862, 2660, 164, "Blacksmithing")
Finish(at, 12)

T.Section("same-stop activities and a level through native Copy")
local main, page = Copy(ns, at, false)
local expanded = Copy(ns, at, true)
local composed = "After making two Rough Sharpening Stones at Sentinel Hill, I reached level 12."
Contains(main, composed, "the reader composes supported activities around the milestone")
Contains(expanded, "2 × Copper Ore", "the harvest receipt remains in Details")
Contains(expanded, "2 × Rough Sharpening Stone", "the craft receipt remains in Details")

T.Section("settled Copy after correction and explicit erasure")
local entry = page.recap.entries[page.open]
local key = assert(ns.JourneyDays.OutingRef(entry.outings[page.piece]))
local note = "I marked the bend. | Remember this."
Check(ns.JournalMemories.SetOutingNote(owner, entry.day, at, note, key), "attach the player's exact note")
mock.now = at + 600 + ns.Sittings.GAP + 120
ns.UI.YourDiary.BookText.Settle(mock.now)
local book = ns.PublishedBook
Check(book.Get(owner, key), "the outing settled")
local settled = Copy(ns, at, false)
Contains(settled, composed, "settlement keeps the composed reading")
Contains(settled, note, "settlement keeps the exact note")
Eq(Copy(ns, at, false), settled, "ordinary rereads keep the settled account")

craft.quantity = 3
ns.Journey.Revise(journey, "workmanship", craft)
local corrected = Copy(ns, at, false)
Contains(corrected, "making three Rough Sharpening Stones", "factual repair updates the corrected quantity")
Contains(corrected, note, "correction keeps the exact note")

local harvestRef = assert(ns.History.RefFor(owner, harvest))
local craftRef = assert(ns.History.RefFor(owner, craft))
book.InvalidateSource(owner, craftRef, true)
Check(ns.History.IsErased(owner, craftRef), "explicit erasure retires the crafting source")
local erased = Copy(ns, at, false)
Contains(erased, "At Sentinel Hill, I reached level 12.", "the independently supported milestone survives erasure")
Contains(erased, note, "erasure keeps the exact note")
local erasedDetails = Copy(ns, at, true)
Contains(erasedDetails, "2 × Copper Ore", "the independent harvest receipt survives")
Check(not erasedDetails:find("Rough Sharpening Stone", 1, true), "the erased receipt stays out of expanded Copy")
Check(ns.History.Resolve(owner, harvestRef), "the surviving receipt still resolves")

T.Section("adjoining outings keep compound names and an authored interruption")
local nextDay = at + T.DAY
Stop(nextDay, 12)
Craft(nextDay, "Elixir of Minor Defense", 5997, 7183, 171, "Alchemy")
Finish(nextDay, 13)
local compound, compoundDetails = Copy(ns, nextDay, false), Copy(ns, nextDay, true)
Contains(compound, "After making two Elixirs of Minor Defense at Sentinel Hill, I reached level 13.",
    "the new sentence puts the plural on the item's head noun")
Contains(compoundDetails, "2 × Elixir of Minor Defense", "Details retain the exact item name and quantity")

local lastDay = nextDay + T.DAY
Stop(lastDay, 13)
local lastCraft = Craft(lastDay, "Rough Sharpening Stone", 2862, 2660, 164, "Blacksmithing")
Finish(lastDay, 14)
local interruption = "Stopped to check the path. | Pin this."
local anchor = { ref = "between-work-and-level", at = lastDay + 150 }
Check(ns.JournalMemories.SetEncounterNote(owner, anchor, interruption), "record the intervening note")
local separate, separateDetails = Copy(ns, lastDay, false), Copy(ns, lastDay, true)
local craftAt = separate:find("I made Rough Sharpening Stones at Sentinel Hill.", 1, true)
local noteAt = separate:find(interruption, 1, true)
local levelAt = separate:find("I reached level 14 at Sentinel Hill.", 1, true)
Check(craftAt and noteAt and levelAt and craftAt < noteAt and noteAt < levelAt,
    "the exact authored note separates the two sentences in recorded order\n" .. separate)
Contains(separateDetails, "2 × Rough Sharpening Stone", "the later craft receipt remains independently visible")
Check(ns.History.Resolve(owner, assert(ns.History.RefFor(owner, lastCraft))), "the earlier erasure leaves the later craft intact")
Eq(Copy(ns, at, false), erased, "reading the later dates cannot change the earlier settled account")

if os.getenv("AD_COMPOSITION_SAMPLE") then
    print("LIVE MAIN\n" .. main .. "\nLIVE DETAILS\n" .. expanded)
    print("SETTLED\n" .. settled .. "\nCORRECTED\n" .. corrected)
    print("AFTER ERASURE\n" .. erased .. "\nDETAILS AFTER ERASURE\n" .. erasedDetails)
    print("NEXT DAY\n" .. compound .. "\nNEXT DAY DETAILS\n" .. compoundDetails)
    print("INTERRUPTED\n" .. separate .. "\nINTERRUPTED DETAILS\n" .. separateDetails)
end
