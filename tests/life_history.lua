local T = ...
local mock, F, Check, Eq, Section = T.mock, T.F, T.Check, T.Eq, T.Section
local ns = T.Boot()
local H = ns.LifeHistory
local owner, companion = ns.ownGUID, F.FRIEND.guid
local at = ns.DayStart(mock.now) - 2 * ns.DAY + 3600
local zone = 1412

Section("one retained quest cycle reads across dates and keeps its attached author writing")
local journey = ns.Journey.Begin(owner, at, 10, zone)
local function Quest(t, cycle, state)
    return ns.Journey.Append(journey, "questEpisodes",
        { t = t, questID = 90001, cycle = cycle, state = state, title = "The Mill Road" }, { mapID = zone })
end
Quest(at, 1, "accepted")
Quest(at + ns.DAY, 1, "objectivesMet")
Quest(at + ns.DAY + 20, 1, "turnedIn")
Quest(at + ns.DAY + 50, 2, "accepted")
local ref = "quest:90001:1"
Check(ns.JournalMemories.SetEncounterNote(owner, { ref = ref, at = at + ns.DAY + 30, mapID = zone },
    "I still remember the wooden bridge."), "the historical source has independent authored writing")
local before = ns.Journey.version
local book = H.Build(owner)
Eq(book.rejected, 0, "the retained outdoor evidence was accepted")
local viaDate = H.Select(book, "date", ns.DayStart(at))
Eq(#viaDate, 1, "the opening date points to its one adventure")
local quest = viaDate[1]
Eq(#quest.blocks, 4, "the same cycle carries three observed changes and the note")
Eq(quest.blocks[1].text, "I took on “The Mill Road”.", "the opening describes the observed acceptance")
Eq(quest.blocks[2].text, "I finished the objectives for “The Mill Road”.", "the work does not claim delivery")
Eq(quest.blocks[3].text, "I turned in “The Mill Road”.", "only a confirmed hand-in closes the task")
Eq(quest.blocks[4].text, "I still remember the wooden bridge.", "authored words stay in their original voice")
Eq(H.Select(book, "place", zone)[1], quest, "a saved place refers to the same document")
Eq(H.Select(book, "adventure", quest.id)[1], quest, "opening the adventure preserves all its blocks")
local tomorrow = H.Select(book, "date", ns.DayStart(at + ns.DAY))
Eq(tomorrow[1], quest, "a later day indexes the same cross-day experience")
Check(tomorrow[2] and tomorrow[2].id ~= quest.id, "a repeatable quest's next cycle stays distinct")
Eq(ns.Journey.version, before, "the preview does not edit its source")

Section("lenses keep one complete account and every accepted memory has a destination")
H.RegisterKind("fixture-occurrence", function(fact) return fact.data.text end)
local other = F.PUG.guid
local function Event(readOwner, i)
    return { owner = readOwner, id = "fixture/" .. i, source = "test-event:" .. i,
        experience = "fixture", scene = i < 24 and "Approach" or "At the bridge", at = at + i,
        title = "A long trip", heading = i < 24 and "Approach" or "At the bridge",
        kind = "fixture-occurrence", people = { [companion] = "Mira Reed" },
        places = { [zone] = "Mulgore" }, items = i == 18 and { [2672] = "A keepsake" } or {},
        data = { text = "I recorded a development " .. i .. "." } }
end
H.RegisterSource(function(readOwner, emit)
    for i = 52, 1, -1 do emit(Event(readOwner, i)) end
    emit(Event(readOwner, 4))
end)

book = H.Build(owner)
Eq(book.rejected, 0, "an equal replay is idempotent")
local adventure = H.Select(book, "person", companion)[1]
Eq(#adventure.blocks, 52, "the complete account does not remove later developments")
Eq(H.Select(book, "keepsake", 2672)[1], adventure, "a keepsake uses the same story and surrounding context")
Eq(H.Select(book, "adventure", adventure.id)[1], adventure, "the same identity holds from the adventure index")
Eq(#H.Keys(book, "person"), 1, "the companion appears once in the index")
Eq(H.Keys(book, "keepsake")[1].label, "A keepsake", "the item label is supplied by the retained source")
for i, block in ipairs(adventure.blocks) do
    Eq(block.at, at + i, "arrival order does not reorder recorded fact " .. i)
    local origin = adventure.coverage[block.supports[1]]
    Eq(origin.blockID, block.id, "accepted fact stays accountable to a rendered block")
    Eq(origin.mode, "main", "all offered important facts remain in the main body")
end

local otherBook = H.Build(other)
local otherAdventure = H.Select(otherBook, "person", companion)[1]
Check(otherAdventure and otherAdventure.id ~= adventure.id and otherAdventure.owner == other,
    "identical source-local IDs stay separate by character")
Eq(H.Select(otherBook, "adventure", adventure.id)[1], nil, "one owner cannot open another owner's adventure")

Section("conflicting, secret, and unrenderable evidence cannot publish an incomplete experience")
H.RegisterSource(function(readOwner, emit)
    if readOwner ~= owner then return end
    local duplicate = Event(readOwner, 4)
    duplicate.data.text = "Another interpretation of the same ID."
    emit(duplicate)
    local invalid = Event(readOwner, 60)
    invalid.experience, invalid.data.text = "restricted", mock.secret("unused")
    emit(invalid)
    emit(Event(other, 80))
    local undated = Event(readOwner, 81)
    undated.experience, undated.at = "invalid-date", 1e300
    emit(undated)
    local empty = Event(readOwner, 90)
    empty.experience, empty.data.text = "unrenderable", nil
    emit(empty)
end)
local partial = H.Build(owner)
Check(partial.rejected > 0, "the preview reports excluded evidence")
Eq(H.Select(partial, "adventure", adventure.id)[1], nil, "a conflict cannot publish a supposedly complete subset")
Eq(H.Select(partial, "adventure", owner .. "/restricted")[1], nil, "restricted strings are excluded")
Eq(H.Select(partial, "adventure", owner .. "/unrenderable")[1], nil, "an empty realization prevents publication")
Eq(H.Select(partial, "adventure", owner .. "/invalid-date")[1], nil, "an unusable timestamp rejects its own experience")
Eq(H.Select(partial, "adventure", quest.id)[1].blocks[1].id, quest.blocks[1].id, "an unrelated valid edition keeps its anchors")

Section("a note retains its anchor when the referenced quest is gone")
local noteID = quest.blocks[4].id
journey.questEpisodes = {}
local authorWords
for _, document in ipairs(H.Build(owner).documents) do
    for _, block in ipairs(document.blocks) do
        if block.id == noteID then authorWords = block.text end
    end
end
Eq(authorWords, "I still remember the wooden bridge.", "an expired source cannot remove the player's words")

Section("an invalid realization cannot suppress attached author writing")
Check(ns.JournalMemories.SetEncounterNote(owner, { ref = "unrenderable", at = at },
    "These are the words I wrote."), "the note has an explicit source anchor")
local rescued = false
for _, document in ipairs(H.Build(owner).documents) do
    for _, block in ipairs(document.blocks) do
        if block.text == "These are the words I wrote." then rescued = document.id:find("/note:", 1, true) end
    end
end
Check(rescued, "the author can still read the note when a generated experience fails publication")
