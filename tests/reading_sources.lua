local T = ...
local Eq, Check, mock = T.Eq, T.Check, T.mock
local ns = T.Boot()
local Sources = ns.ReadingSources
local owner, alt = ns.ownGUID, "Player-1-00000099"
local opened = mock.now

local function Page(session, number, words, terminal, locale, identity)
    return Sources.CapturePage(session, {
        title = "The folded letter", page = number, text = words, terminal = terminal,
        locale = locale or "enUS", identity = identity, where = { mapID = 1429 },
    })
end

local function Index()
    return ns.JourneyDays.Build(ns.Journey.For(owner), { me = owner, now = mock.now }, { zones = {} })
end

T.Section("acquired pages are private, chronological and immutable")
Check(Sources, "the deployed manifest loads the source store")
ns.ShareDiary(true)
ns.InitDB()
Check(ns.diaryShared, "the test uses one shared diary with separate character profiles")
local a = {}
local one = Page(a, 1, "The road out", false, nil, "verified-edition")
local third = Page(a, 3, "The orchard", true, nil, "verified-edition")
Eq(Page(a, 1, "The road out", false, nil, "verified-edition"), one, "duplicate native page is coalesced in an opening")
local current = Sources.Read(owner, one)
Eq(#current.fragments, 2, "only displayed pages")
Eq(current.ending, 3, "ending was observed")
Eq(current.complete, false, "the unacquired page is a gap")
Eq(Sources.Read(alt, one), nil, "another viewer cannot see acquired content")
local saved = AdventurersDiaryCharDB
AdventurersDiaryCharDB = { schema = 2, dayReading = { chapters = {} } }
ns.InitDB()
ns.ownGUID = alt
local other = Page({}, 2, "Moonstone", false, nil, "verified-edition")
Check(other, "the other character can independently acquire page two")
AdventurersDiaryCharDB = saved
ns.InitDB()
ns.ownGUID = owner
Eq(#Sources.Search(owner, "Moonstone"), 0, "another profile's words cannot match")
Eq(#Sources.Read(owner, one).fragments, 2, "the other profile never fills the gap")

local index = Index()
local day, k = ns.JourneyDays.OutingAt(index, opened)
local outing = ns.JourneyDays.ChapterDate(day, day.outings[k])
Check(outing.ref, "a source alone has an outing and durable reference")
Eq(ns.Journey.Mine(), nil, "reading does not start a route")
ns.Journey.Begin(owner, opened, 12, 1429)
Check(ns.Journey.Delete(owner), "delete only the road")
Check(ns.JourneyDays.ResolveOuting(Index(), outing.ref), "the acquired document anchors its outing without the road")
Eq(#Sources.ForOuting(owner, outing), 2, "the outing includes just its own snapshots")
mock.now = opened + 24 * 60 * 60
local second = Page({}, 2, "Moonstone", false, nil, "verified-edition")
Eq(Sources.Read(owner, one).complete, true, "later acquired page fills the current set")
Eq(Sources.Read(owner, one, outing.to - 1).complete, false, "the historical reading keeps its gap")
Eq(Sources.Read(owner, second, outing.to - 1), nil, "a direct future link is rejected")
Eq(Sources.Read(owner, second, "invalid"), nil, "an invalid scope cannot expand to the present")
Eq(#Sources.Search(owner, "Moonstone", outing.to - 1), 0, "historical search has the same cutoff")
Eq(#Sources.Search(owner, "Moonstone"), 1, "current search can find the exact acquired page")
Eq(Sources.Search(owner, "Moonstone")[1].id, second, "search targets the matching text")
current.selected.text = "tampered"
current.fragments[1].where.mapID = 1
Eq(Sources.Read(owner, one).selected.text, "The road out", "returned snapshots cannot be overwritten")
Eq(Sources.Read(owner, one).selected.where.mapID, 1429, "returned place is independent")

T.Section("editions, endings and repeated visits")
local anonymous = Page({}, 1, "A different letter")
local otherLocale = Page({}, 2, "Pierre de lune", false, "frFR", "verified-edition")
Eq(Sources.Read(owner, anonymous).ending, nil, "unknown ending is retained")
Eq(#Sources.Read(owner, anonymous).fragments, 1, "same title cannot identify a document")
Eq(#Sources.Read(owner, otherLocale).fragments, 1, "locales cannot fill each other's gaps")
local rich = Page({}, 1, '<HTML><BODY><H1>Seal</H1><P>Open &amp; read<br/>the |Hitem:1|hletter|h. || Ink</P></BODY></HTML>')
Eq(Sources.Read(owner, rich).selected.text, "Seal\n\nOpen & read\nthe letter. | Ink",
    "native formatting keeps line breaks and wording without active links")
Eq(Sources.Search(owner, "the letter. | Ink")[1].id, rich, "the archive searches the readable wording")
Eq(Sources.Search(owner, "read the letter")[1].id, rich, "a search matches phrases across layout breaks")
local function Say(session, text, step)
    return Sources.CaptureDialogue(session, { text = text, speaker = "A guard", encounter = "guard-1", step = step })
end
local visit = {}
local hello = Say(visit, "The road is closed", 1)
local reply = Say(visit, "The bridge is open", 2)
local repeatLine = Say(visit, "The road is closed", 3)
Check(hello ~= repeatLine and reply ~= repeatLine, "return to identical wording is still a later step")
Eq(Say(visit, "The road is closed", 3), repeatLine, "saving the same line twice is idempotent")
Eq(Sources.Read(owner, reply).fragments[1].id, hello, "reply preserves preceding saved line")
Eq(Sources.Read(owner, reply).fragments[3].id, repeatLine, "reply preserves subsequent saved line")
local revisit = Say({}, "The road is closed", 1)
Eq(#Sources.Read(owner, revisit).fragments, 1, "a revisit appends a separate encounter")

T.Section("dated notes link exactly and survive source removal")
local note = Sources.AddNote(owner, outing, second, "Does this name refer to the orchard?")
Check(note, "attach an acquired later source to the earlier outing")
Eq(note.at, mock.now, "the note is dated when authored")
Eq(Sources.NotesForOuting(owner, outing)[1].sourceID, second, "the backlink identifies the acquired page")
local sameSecond = Page({}, 4, "A later postscript", true, nil, "verified-edition")
Check(Sources.Read(owner, sameSecond, note.at), "a current reading can open the same-second postscript")
Eq(Sources.Read(owner, sameSecond, note.at, note.id), nil, "a backlink excludes acquisitions after it in the same second")
Eq(#Sources.NotesForOuting(alt, outing), 0, "another viewer cannot see the note")
local longText = string.rep("Č", 2000)
local longNote = Sources.AddNote(owner, outing, second, longText)
Eq(longNote.text, longText, "all readable characters from the standard editor survive saving")
Check(not Sources.EditNote(owner, longNote.id, string.rep("x", Sources.MAX_NOTE_BYTES + 1)),
    "an oversized draft is rejected without cutting it")
Check(Sources.DeleteNote(owner, longNote.id), "remove the long fixture note")
mock.now = mock.now + 1
Check(Sources.EditNote(owner, note.id, "The name might refer to the orchard."), "edit a dated note")
local edited = Sources.NotesForOuting(owner, outing)[1]
Eq(edited.at, note.at, "an edit preserves the original authored date")
Eq(edited.editedAt, mock.now, "the edit carries its own date")
Eq(edited.originalText, note.text, "the original wording is retained")
Check(Sources.DeleteSource(owner, second), "forget the selected document")
Eq(Sources.Read(owner, second), nil, "the removed page cannot open")
Eq(#Sources.Search(owner, "Moonstone"), 0, "the removed text cannot be found")
Eq(Sources.NotesForOuting(owner, outing)[1].sourceID, nil, "removed source leaves no backlink or preview")
index = Index()
day, k = ns.JourneyDays.ResolveOuting(index, outing.ref)
Check(day, "an authored note keeps its source-only outing reachable after removal")
Eq(Sources.NotesForOuting(owner, ns.JourneyDays.ChapterDate(day, day.outings[k]))[1].id, note.id,
    "the note remains attached to that outing")
Check(Sources.DeleteNote(owner, note.id), "remove the authored note")
Eq(#Sources.NotesForOuting(owner, outing), 0, "the note no longer appears")
ns.WipeData()
Eq(#Sources.Search(owner, ""), 0, "delete all data clears the character's sources")
