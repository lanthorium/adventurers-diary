local T = ...
local Eq, Check, mock = T.Eq, T.Check, T.mock
local ns = T.Boot()
local Days, Memories = ns.JourneyDays, ns.JournalMemories
local me, other = ns.ownGUID, T.F.STRANGER.guid
local start = ns.DayStart(mock.now) + 36000
mock.now = start + 4000

local function Stop(id, a, b, map, label)
    return { diaryRecordID = id, from = start + a, to = start + b, mapID = map, subZone = label,
        kind = "stop", x = 0.45, y = 0.45, seconds = b - a, act = { questsIn = 1 } }
end

local function Build(journey, who, visits)
    local ctx = { me = who or me, now = mock.now, visits = visits }
    return Days.Build(journey, ctx, { zones = {} }), ctx
end

local function Read(index, context, journey, at)
    local day, k = Days.OutingAt(index, at or start)
    Days.Prepare(index, day, journey, context)
    local piece = day.pieces[k]
    return day, piece, Days.Passages(piece, journey, context)
end

T.Section("book, outing and passage identities survive reload and a changed split")
local journey = ns.Journey.Begin(me, start, 13, 1412)
ns.Sittings.Note(journey, start)
ns.Sittings.Note(journey, start + 3000)
local firstID, laterID, newID = ns.NewJourneyID(), ns.NewJourneyID(), ns.NewJourneyID()
local first = Stop(firstID, 0, 1200, 1412, "Red Rocks")
local later = Stop(laterID, 1200, 2500, 1413, "The Crossroads")
journey.segments = { first, later }
local index, ctx = Build(journey)
local day, piece, phases = Read(index, ctx, journey)
local entryRef, firstPassage, laterPassage = Days.OutingRef(piece), Days.PassageRef(piece, phases[1]), Days.PassageRef(piece, phases[2])
Check(entryRef and firstPassage and laterPassage and firstPassage ~= laterPassage, "canonical outing and two independent passages")
Eq(Days.ResolveOuting(index, entryRef), day, "the entry reference targets the canonical outing")
Eq(Days.ResolvePassage(piece, journey, ctx, laterPassage).from, start + 1200, "the second passage opens at its source")
Check(Memories.SetOutingNote(me, day.day, start, "An evening by the crossroads.", entryRef), "save a margin with the entry")
Check(Memories.KeepOuting(me, day, 1), "keep the entry's observed excerpt")

ns.InitDB()
Eq(Days.ResolveOuting(index, entryRef), nil, "a prior runtime index cannot be used after reload")
local oldDate = day.day
local aBitEarlier = Stop(newID, 1000, 1200, 1413, "The Crossroads")
first = Stop(firstID, 0, 1000, 1412, "Red Rocks")
journey.segments = { first, aBitEarlier, later }
index, ctx = Build(journey)
day, piece, phases = Read(index, ctx, journey)
Eq(Days.OutingRef(piece), entryRef, "the same sitting still owns the same outing")
Eq(Days.PassageRef(piece, phases[1]), firstPassage, "the opening passage's ID is preserved")
Eq(Days.ResolvePassage(piece, journey, ctx, laterPassage).from, start + 1000,
    "the retained arrival redirects the old passage into the new split")
Eq(Memories.Find(index, me, "the crossroads")[1].outingRef, entryRef, "generated search targets the durable outing")
local moved = Memories.GetOuting(me, oldDate + ns.DAY, start + 700, entryRef)
Eq(moved.note, "An evening by the crossroads.", "an independently relabelled day can still read the attached note")
Check(moved.kept, "the same reference finds the retained excerpt")
local noteEdit = Memories.SetOutingNote(me, oldDate + ns.DAY, start + 700, "Meet here again.", entryRef)
Check(noteEdit, "edit the same note through its reference while the date label differs")
Eq(Memories.GetOuting(me, oldDate, start, entryRef).note, "Meet here again.", "the old date still owns one authored record")
Eq(#Memories.Outings(me, oldDate + ns.DAY), 0, "relabelled edits do not clone or move the note")
Eq(Memories.GetOuting(other, oldDate, start, entryRef), nil, "another owner's note store is independent")

journey.segments = { first, Stop(newID, 1000, 2500, 1413, "The Crossroads") }
index, ctx = Build(journey)
day, piece = Read(index, ctx, journey)
Eq(Days.ResolvePassage(piece, journey, ctx, laterPassage), nil, "an erased passage anchor cannot attach to a similar new stop")

T.Section("replaced sources at the same time never inherit older destinations")
local gap = start + 3200
local oldVisit = ns.Instances.New({ startedAt = gap, me = me })
index = Build(journey, me, { oldVisit })
local visitDay, k = Days.OutingAt(index, gap)
local visitRef = Days.OutingRef(visitDay.outings[k])
Check(visitRef and visitRef ~= entryRef, "a source outside a sitting owns a separate entry")
local newVisit = ns.Instances.New({ startedAt = gap, me = me })
index = Build(journey, me, { newVisit })
Eq(Days.ResolveOuting(index, visitRef), nil, "a new visit cannot take the erased visit's entry ID")

local archive = index
ns.WipeData()
Eq(Days.ResolveOuting(archive, entryRef), nil, "an index from before the wipe cannot return old data")
journey = ns.Journey.Begin(me, start, 13, 1412)
ns.Sittings.Note(journey, start)
ns.Sittings.Note(journey, start + 3000)
journey.segments = { Stop(ns.NewJourneyID(), 0, 1200, 1412, "Red Rocks") }
index = Build(journey)
Eq(Days.ResolveOuting(index, entryRef), nil, "a replacement outing at the same time keeps a new identity")
Eq(#Memories.Outings(me, oldDate), 0, "erasure removed the kept excerpt and author text")

T.Section("a loose chapter keeps its attachments when a sitting covers its source")
ns.WipeData()
journey = ns.Journey.Begin(me, start, 13, 1412)
ns.Sittings.Note(journey, start)
ns.Sittings.Note(journey, start + 600)
local looseAt = start + 1200
local opening = Stop(ns.NewJourneyID(), 0, 1200, 1412, "Red Rocks")
local looseStop = Stop(ns.NewJourneyID(), 1200, 2500, 1413, "The Crossroads")
journey.segments = { opening, looseStop }
index, ctx = Build(journey)
local looseDay, loosePiece = Read(index, ctx, journey, looseAt)
local _, looseIndex = Days.ResolveOuting(index, loosePiece.outingRef)
local looseRef, loosePhase = loosePiece.outingRef, loosePiece.passageRef
Check(looseRef and loosePhase and looseIndex == 2, "loose source has its own chapter and opening")
Check(Memories.SetOutingNote(me, looseDay.day, looseAt, "An unexpected detour.", looseRef), "annotate the loose source")
Check(Memories.KeepOuting(me, looseDay, looseIndex), "keep the original loose excerpt")

ns.Sittings.Note(journey, start + 3000)
index, ctx = Build(journey)
day, piece = Read(index, ctx, journey)
local canonicalDay, canonicalIndex = Days.ResolveOuting(index, looseRef)
Eq(canonicalDay, day, "the retained source resolves the former chapter")
Eq(canonicalIndex, 1, "the alias opens the covering sitting")
Check(piece.outingRef ~= looseRef, "the sitting retains its own identity")
local resolved = Days.ResolvePassage(piece, journey, ctx, loosePhase)
Eq(resolved and resolved.from, looseAt, "the former opening resolves where its source falls in the sitting")
local attached = Memories.OutingAttachments(me, day, canonicalIndex)
Eq(#attached, 1, "the original record is the only attachment")
Eq(attached[1].id, looseRef, "the displayed attachment retains its original identity")
Eq(attached[1].memory.note, "An unexpected detour.", "the chapter still displays the authored note")
Check(attached[1].memory.kept, "the chapter still displays the original excerpt")
Eq(Memories.KeepOuting(me, day, canonicalIndex), false, "keeping the chapter again leaves the original excerpt intact")
local result = Memories.Find(index, me, "unexpected detour")[1]
Eq(result.outingRef, looseRef, "search still targets the visible attachment")

Check(Memories.SetOutingNote(me, day.day, start, "Started at Red Rocks.", piece.outingRef), "save an independent chapter margin")
attached = Memories.OutingAttachments(me, day, canonicalIndex)
Eq(#attached, 2, "independent attachments coexist on the joined chapter")
Eq(attached[1].memory.note, "Started at Red Rocks.", "the original sitting note retains its wording")
Eq(attached[2].memory.note, "An unexpected detour.", "the joined note retains its wording")

journey.segments = { opening }
index, ctx = Build(journey)
day, piece = Read(index, ctx, journey)
Eq(Days.ResolveOuting(index, looseRef), nil, "an erased loose source no longer resolves through the sitting")
Eq(Days.ResolvePassage(piece, journey, ctx, loosePhase), nil, "the erased source's opening cannot use the sitting's start")
Eq(#Memories.OutingAttachments(me, day, 1), 1, "the chapter only displays the attachment supported by current evidence")
Eq(#Memories.Outings(me, day.day), 2, "the written note and kept excerpt remain independently accessible after source loss")
