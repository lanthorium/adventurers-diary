local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local ns = T.Boot()
local Book, owner = ns.PublishedBook, ns.ownGUID
local stranger = T.F.STRANGER.guid
local scope, later = "e:1", "e:2"
local start = ns.Now()

local function Part(at, text, support, people)
    return { from = at, to = at + 10, blocks = {
        { at = at, text = text, key = "story", support = support or {}, people = people or {}, stories = {} },
    } }
end

local function Edition(title, ...)
    local parts = { ... }
    return { title = title, through = parts[#parts].to, parts = parts }
end

local function Clone(data)
    if type(data) ~= "table" then return data end
    local copy = {}
    for key, value in pairs(data) do copy[key] = Clone(value) end
    return copy
end

local function Certified(part, descriptions)
    local block = part.blocks[1]
    block.claims, block.claimsComplete = Book.Claims(owner, block.text, descriptions,
        block.support, nil, nil, part.to)
    return part
end

Section("a version 10 diary starts a published book without republishing old prose")
local oldNotes = { [1] = { text = "My own words", about = {} } }
AdventurersDiaryCharDB.data = { schema = 10, notes = oldNotes, journalOutings = { [owner] = {} },
    characters = {}, sightings = {} }
ns.InitDB()
Eq(ns.db.schema, 20, "the manuscript owner has a versioned layout")
Eq(ns.db.notes[1].text, oldNotes[1].text, "the existing note retains its original text")
Eq(Book.StartedAt(), start, "automatic publication starts at migration")
Eq(Book.Get(owner, scope), nil, "migration does not generate old editions")

Section("claim projections repair one construction and retain independent literal words")
local route = ns.Journey.Begin(owner, start, 12, 1436)
local left = ns.Campfire.Add(route, start + 2, { mapID = 1436, subZone = "Oak Bank" })
local right = ns.Campfire.Add(route, start + 3, { mapID = 1436, subZone = "Ford" })
local leftRef, rightRef = ns.History.Ref(left), ns.History.Ref(right)
local claim = ns.UI.JourneyText.Narrative.Claim
local function Joined(leftWords, rightWords, extra, leftFields)
    local support = Book.Dependencies(owner, { leftRef, rightRef })
    local descriptions = {
        claim("campfire.rested", "left-place", left.t, leftWords,
            { { ref = leftRef, fields = leftFields or { "subZone" } } }, { place = left.subZone }),
        claim("campfire.rested", "right-place", right.t, rightWords,
            { { ref = rightRef, fields = { "subZone" } } }, { place = right.subZone }),
    }
    if extra then descriptions[#descriptions + 1] = claim("campfire.new-detail", "new-detail", right.t, extra,
        { { ref = rightRef, fields = { "mapID" } } }) end
    return Edition("Places", Certified(Part(start, leftWords .. " " .. rightWords .. (extra and " " .. extra or ""), support), descriptions))
end
local supported = Joined("I rested at Oak Bank.", "The fire by the Ford was enough.")
Check(supported.parts[1].blocks[1].claimsComplete, "every construction has selected historical evidence")
local located = Joined("I rested at Oak Bank in Westfall.", "The fire by the Ford was enough.", nil, { "subZone", "mapID" })
local openingVersion = supported.parts[1].blocks[1].claims[1].sources[1].version
local priorKnowledge = supported.parts[1].blocks[1].claims[1].knowledge
Check(Book.Write(owner, "e:claims", supported), "the certificate is valid in a dated edition")
right.quantity = 2
ns.Journey.Touch()
Eq(Book.RepairEdition(supported, Book.SourceSignature(owner)), supported, "unrelated added detail does not trigger repair")
left.subZone = "Ash Bank"
ns.Journey.Touch()
local changed = Joined("I rested at Ash Bank.", "I rested at the Ford.")
local repaired = Book.RepairEdition(supported, Book.SourceSignature(owner), nil, function() return changed.parts[1].blocks end)
local fixed = repaired.parts[1].blocks[1]
Eq(fixed.text, "I rested at Ash Bank. The fire by the Ford was enough.", "repair retains the unchanged construction byte-for-byte")
Check(fixed.claims[1].sources[1].version ~= openingVersion, "correction advances the contradicted assertion version")
Eq(ns.History.ResolveAt(owner, leftRef, priorKnowledge).record.subZone, "Oak Bank", "old knowledge preserves its original place")
Eq(fixed.text:sub(fixed.claims[2].first, fixed.claims[2].last), "The fire by the Ford was enough.",
    "repair updates certificate ranges to the resulting literal text")
local enriched = Joined("I rested at Ash Bank.", "I rested at the Ford.", "I explored Westfall.")
local rejected = Book.RepairEdition(supported, Book.SourceSignature(owner), nil, function() return enriched.parts[1].blocks end)
Eq(#rejected.parts[1].blocks, 0, "an additional claim cannot use a correction to enter a frozen passage")
local wider = Joined("I rested at Ash Bank in Westfall.", "I rested at the Ford.", nil, { "subZone", "mapID" })
local rejectedFields = Book.RepairEdition(supported, Book.SourceSignature(owner), nil,
    function() return wider.parts[1].blocks end)
Eq(#rejectedFields.parts[1].blocks, 0, "the same event cannot acquire a previously unselected field during repair")
left.subZone = nil
ns.Journey.Touch()
local zoneOnly = Joined("I rested in Westfall.", "I rested at the Ford.", nil, { "mapID" })
local narrowed = Book.RepairEdition(located, Book.SourceSignature(owner), nil,
    function() return zoneOnly.parts[1].blocks end)
Eq(narrowed.parts[1].blocks[1].text, "I rested in Westfall. The fire by the Ford was enough.",
    "removing the campfire landmark keeps its zone and the independent literal sentence")
left.subZone = "Ash Bank"
ns.Journey.Touch()
local preview = assert(Book.Preview(owner, "e:claims", changed))
left.subZone = "Pine Bank"
ns.Journey.Touch()
Eq(Book.Accept(preview), false, "acceptance revalidates staged claims before activating any part")

Section("a removed transaction also clears directional proof and leaves other receipts")
local childOnly = Edition("Trade", Part(start, "Removed outgoing item", { ["trade:18:given:2"] = "old" }),
    Part(start + 10, "Other receipt", { ["trade:180:given:2"] = "other" }))
Check(Book.Write(owner, "e:trade-children", childOnly), "an edition can cite an individual receipt line")
Book.InvalidateSource(owner, "trade:18")
local scrubbed = Book.Get(owner, "e:trade-children")
Eq(#scrubbed.parts[1].blocks, 0, "erasing a receipt removes wording tied only to the affected slot")
Eq(scrubbed.parts[2].blocks[1].text, "Other receipt", "an unrelated transaction remains byte-for-byte")

Section("a closed legacy chapter can be published by explicit approval")
local legacy = Edition("Historic route", Part(start - 300, "A memory kept from before the published book"))
Eq(Book.Preview(owner, scope, legacy), nil, "preview requires authority for first publication")
local firstRequest = Book.Preview(owner, scope, legacy, true)
local racingRequest = Book.Preview(owner, scope, legacy, true)
Check(firstRequest and Book.Valid(firstRequest), "a first publication is eligible for review")
Eq(Book.Get(owner, scope), nil, "review alone publishes nothing")
Check(Book.Accept(firstRequest), "approval creates the original published edition")
Eq(Book.Accept(firstRequest), false, "a first publication cannot be retried")
Eq(Book.Accept(racingRequest), false, "another seal makes the proposed first edition stale")
Eq(Book.Get(owner, scope), legacy, "competing requests cannot overwrite a first edition")
Eq(Book.CanUndo(owner, scope), false, "the first publication is not a rewrite")
local beforeSeal = Book.Preview(owner, later, legacy, true)
local timely = Edition("Published while reviewing", Part(start - 300, "The live account"))
Check(Book.Write(owner, later, timely), "the normal publisher may seal while a first preview is open")
Eq(Book.Accept(beforeSeal), false, "an approved historical preview cannot supplant that live edition")
Eq(Book.Get(owner, later), timely, "the competing live edition stays active")

Section("rewrite and undo keep later seals in their original scopes")
local first = Part(start, "Original")
local old = Edition("Original title", first)
local rewritten = Edition("Revised title", Part(start, "Revised"))
Check(Book.Write(owner, scope, old), "a closed scope can be published")
Eq(Book.Write(stranger, scope, old), false, "one character cannot publish for another")
local proposal = Book.Preview(owner, scope, rewritten)
Check(proposal and Book.Valid(proposal), "a preview leaves the old edition active")
Eq(Book.Get(owner, scope).parts[1].blocks[1].text, "Original", "preview leaves existing words untouched")
local append = Part(start + 20, "Newer words in this scope")
local independent = Edition("Independent title", Part(start + 40, "Newer scope"))
Check(Book.Write(owner, scope, Edition(old.title, first, append), "append"), "ongoing play appends a separate part")
Check(Book.Write(owner, later, independent), "another scope can seal while approval waits")
Check(Book.Valid(proposal) and Book.Accept(proposal), "approval accepts the unchanged previewed prefix")
local active = Book.Get(owner, scope)
Eq(active.title, "Revised title", "written title advances with the edition")
Eq(active.parts[1].blocks[1].text, "Revised", "only the previewed words are replaced")
Eq(active.parts[2], append, "the live tail enters the approved edition once")
Eq(Book.Accept(proposal), false, "approval cannot be replayed")

ns.SaveDB()
AdventurersDiaryDB, AdventurersDiaryCharDB = Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB)
mock.now = start + 100
ns.InitDB()
Eq(Book.StartedAt(), start, "the original activation survives reload")
Eq(Book.Get(owner, scope).parts[2].blocks[1].text, "Newer words in this scope", "newer prose survives serialization")
Check(Book.CanUndo(owner, scope), "the last approved rewrite can be undone after reload")
Eq(Book.Undo(owner, scope, function() end), false, "an unavailable safe edition leaves the current one untouched")
Check(Book.Undo(owner, scope), "undo restores the prior written prefix")
active = Book.Get(owner, scope)
Eq(active.title, "Original title", "undo restores the original title")
Eq(active.parts[1].blocks[1].text, "Original", "undo restores the prior words")
Eq(active.parts[2].blocks[1].text, "Newer words in this scope", "undo preserves the tail")
Eq(Book.Get(owner, later).parts[1].blocks[1].text, "Newer scope", "undo preserves another scope")
Eq(Book.CanUndo(owner, scope), false, "one undo is available")

Section("correction, source deletion, and privacy invalidate staged text")
local corrected = Edition("Accurate", Part(start, "Corrected"))
local another = Edition("Preview", Part(start, "Previewed words"))
Check(Book.Write(owner, scope, Edition(old.title, first)), "prepare a fixed reading scope")
proposal = Book.Preview(owner, scope, another)
Check(Book.Write(owner, scope, corrected), "a confirmed correction replaces the affected edition")
Eq(Book.Accept(proposal), false, "staged prose cannot overwrite a correction")
Eq(Book.Get(owner, scope), corrected, "the correction remains current")

local scene = Part(start, "I met Bram.", { ["card:11"] = "record digest" }, { [stranger] = true })
local retained = Part(start + 20, "A solo outing")
Check(Book.Write(owner, scope, Edition("A chapter", scene, retained)), "publish supported paragraphs")
proposal = Book.Preview(owner, scope, Edition("A different chapter", Part(start, "Omit the encounter"), retained))
Check(Book.Accept(proposal), "stage and approve the revised selection")
Check(Book.CanUndo(owner, scope), "prior words are retained for undo")
Book.InvalidateSource(owner, "card:unrelated")
Check(Book.CanUndo(owner, scope), "deleting an unrelated source leaves safe undo available")
proposal = Book.Preview(owner, scope, Edition("A chapter", scene, retained))
Book.InvalidateSource(owner, "card:11")
Eq(Book.Accept(proposal), false, "a staged rewrite cannot introduce a deleted source")
Check(Book.CanUndo(owner, scope) and Book.Undo(owner, scope), "undo restores the remaining safe prior prose")
Eq(#Book.Get(owner, scope).parts[1].blocks, 0, "undo cannot restore prose supported by a deleted source")
Eq(Book.Get(owner, scope).parts[2].blocks[1].text, "A solo outing", "undo retains unrelated prior prose")

Check(Book.Write(owner, scope, Edition("A chapter", scene, retained)), "prepare a person erasure case")
proposal = Book.Preview(owner, scope, Edition("Another chapter", scene, retained))
ns.ForgetEverywhere(stranger)
Eq(Book.Accept(proposal), false, "a staged rewrite cannot restore a forgotten person")
Eq(#Book.Get(owner, scope).parts[1].blocks, 0, "the persisted paragraph naming that person is erased")
Eq(Book.Get(owner, scope).parts[2].blocks[1].text, "A solo outing", "unrelated text is preserved byte for byte")
Book.Delete(owner)
Eq(Book.Get(owner, scope), nil, "deleting a character route removes its published prose")
Eq(Book.Get(owner, later), nil, "all published scopes for that character are removed")

Section("an exact set of dated rewrites activates or undoes together")
local freshKey = "e:3"
local a = Edition("First", Part(start, "Original first"))
local b = Edition("Second", Part(start + 30, "Original second"))
local aNew = Edition("First revised", Part(start, "Reworded first"))
local bNew = Edition("Second revised", Part(start + 30, "Reworded second"))
local fresh = Edition("Newly written", Part(start + 60, "First historical wording"))
Check(Book.Write(owner, scope, a) and Book.Write(owner, later, b), "prepare an existing two-chapter book")
Eq(Book.PreviewBatch(owner, {
    { key = scope, edition = aNew }, { key = scope, edition = aNew },
}), nil, "a request cannot stage two replacements for one scope")
local requests = {
    { key = scope, edition = aNew }, { key = later, edition = bNew },
    { key = freshKey, edition = fresh, allowNew = true },
}
local batch = assert(Book.PreviewBatch(owner, requests))
local laterCorrection = Edition("Corrected second", Part(start + 30, "Corrected second"))
Check(Book.Write(owner, later, laterCorrection), "correct one scope after the batch preview")
Eq(Book.Accept(batch), false, "a competing correction prevents the entire batch")
Eq(Book.Get(owner, scope), a, "the earlier scope is never partly replaced")
Eq(Book.Get(owner, freshKey), nil, "a stale batch also publishes none of its new scopes")
Check(Book.Write(owner, later, b), "restore a new baseline for the next preview")

batch = assert(Book.PreviewBatch(owner, requests))
local tail = Part(start + 15, "Later facts in the first chapter")
Check(Book.Write(owner, scope, Edition(a.title, a.parts[1], tail), "append"), "allow a separate live tail during review")
Check(Book.Accept(batch), "accept the exact batch")
Eq(Book.Get(owner, scope).parts[2], tail, "the later live words enter the accepted edition once")
Eq(Book.Get(owner, later), bNew, "the second scope is switched with the first")
Eq(Book.Get(owner, freshKey), fresh, "the explicitly previewed historical scope also publishes")
Eq(Book.Accept(batch), false, "a consumed batch preview cannot be accepted again")
local freshTail = Part(start + 75, "Later play for the new chapter")
Check(Book.Write(owner, freshKey, Edition(fresh.title, fresh.parts[1], freshTail), "append"),
    "a newly written chapter can receive later independent words")
local independentKey = "e:4"
local laterFirst = Edition("Independent first edition", Part(start + 120, "A separate first edition"))
Check(Book.Accept(assert(Book.Preview(owner, independentKey, laterFirst, true))),
    "another chapter can be published for the first time after a whole-book rewrite")
Check(Book.CanUndoBatch(owner), "independent first publication leaves the previous rewrite available")
ns.SaveDB()
AdventurersDiaryDB, AdventurersDiaryCharDB = Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB)
ns.InitDB()
Check(Book.CanUndoBatch(owner), "the prior set remains available after a save and load")
Eq(Book.UndoBatch(owner, function(source, edition) if source ~= later then return edition end end), false,
    "a failed reconciliation cannot undo part of the book")
Eq(Book.Get(owner, scope).title, aNew.title, "the first scope stays accepted when undo cannot reconcile another")
Check(Book.UndoBatch(owner), "undo restores the entire earlier book")
Eq(Book.Get(owner, scope).parts[1].blocks[1].text, "Original first", "undo restores the earlier words")
Eq(Book.Get(owner, scope).parts[2].blocks[1].text, tail.blocks[1].text, "undo preserves the accepted live tail")
Eq(Book.Get(owner, later).title, b.title, "undo also restores the second chapter")
Eq(Book.Get(owner, independentKey).title, laterFirst.title, "undo preserves the independent first edition")
Eq(#Book.Get(owner, freshKey).parts, 1, "undo removes the new historical prefix")
Eq(Book.Get(owner, freshKey).parts[1].blocks[1].text, freshTail.blocks[1].text,
    "the new chapter's later words remain readable by themselves")
Eq(Book.CanUndoBatch(owner), false, "one undo consumes the whole receipt")

local erased = Edition("Prior contact", Part(start, "An older meeting", { ["card:12"] = "known" }))
Check(Book.Write(owner, scope, erased), "prepare prior text with a support that will be erased")
batch = assert(Book.PreviewBatch(owner, { { key = scope, edition = aNew }, { key = later, edition = bNew } }))
Check(Book.Accept(batch), "the active batch removes that old sentence")
Book.InvalidateSource(owner, "card:12")
Check(Book.CanUndoBatch(owner) and Book.UndoBatch(owner), "erasure leaves the safe previous edition eligible for batch undo")
Eq(#Book.Get(owner, scope).parts[1].blocks, 0, "erasure cannot be reversed through a dormant previous edition")
Eq(Book.Get(owner, later).title, b.title, "unaffected chapters still undo together")

Section("dated and subject editions share source repair, erasure, and reload")
local subjectKey = "quest:9971"
local route = ns.Journey.Begin(owner, start, 12, 1436)
local quest = ns.Journey.Append(route, "questEpisodes", { t = start, title = "Borrowed Lantern", questID = 9971,
    state = "turnedIn", cycle = 1 }, { mapID = 1436 })
local ref = assert(ns.History.Ref(quest, "questEpisodes"))
local function QuestPart(text)
    local support, people = Book.Dependencies(owner, { ref })
    local part = Part(start, text, support, people)
    part.blocks[1].source = ref
    return part, support
end
local sourced, support = QuestPart("I returned the Borrowed Lantern.")
Check(support[ref], "the manuscript dependency resolves through shared history")
local quiet = Part(start + 300, "I rested near the coast.")
local subject = Edition("The Borrowed Lantern", sourced, quiet)
subject.titleSupport, subject.fallbackTitle = support, "Quest history"
Eq(Book.SubjectWrite(stranger, subjectKey, subject), false, "a character cannot write another character's subject")
Check(Book.SubjectWrite(owner, subjectKey, subject), "publish the subject explicitly")
Eq(Book.Get(owner, subjectKey), nil, "subject manuscripts are not part of dated enumeration")
Check(Book.Write(owner, scope, Edition("A day", sourced, quiet)), "publish a dated view of the same source")
ns.SaveDB()
AdventurersDiaryDB, AdventurersDiaryCharDB = Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB)
ns.InitDB()
route = ns.Journey.For(owner)
quest = ns.History.Resolve(owner, ref).record
Eq(Book.SubjectGet(owner, subjectKey).title, subject.title, "subject publication survives a real load")
quest.title = "The Lost Lantern"
ns.Journey.Touch()
local stamp = Book.ViewRevision()
local revised = Book.SubjectReconcile(owner, subjectKey, function()
    local updated = QuestPart("I returned the Lost Lantern.")
    return updated.blocks[1]
end)
Eq(revised.title, "Quest history", "a contradicted title falls back to known wording")
Eq(revised.parts[1].blocks[1].text, "I returned the Lost Lantern.", "only the contradicted subject paragraph is rebuilt")
Eq(revised.parts[2].blocks[1].text, "I rested near the coast.", "unrelated subject text stays literal")
Check(Book.ViewRevision() > stamp, "repair invalidates open view data")
route.questEpisodes = {}
ns.Journey.Touch()
Eq(Book.SubjectReconcile(owner, subjectKey), revised, "ordinary evidence age-out cannot contradict published words")
Book.InvalidateSource(owner, ref)
Eq(#Book.SubjectGet(owner, subjectKey).parts[1].blocks, 0, "explicit erasure clears the subject projection")
Eq(#Book.Get(owner, scope).parts[1].blocks, 0, "the same erasure clears the dated projection")
Eq(Book.Get(owner, scope).parts[2].blocks[1].text, "I rested near the coast.", "erasure spares an independent paragraph")

Section("Removing the road removes its wording and preserves independent subject history")
local lostRoad = Part(start, "I walked through the Vale.", { ["r:8000"] = "aged route support" })
lostRoad.blocks[1].route = true
local meeting = Part(start + 20, "We met in a group.", { ["s:8000"] = "session support" })
local mixed = Edition("A road to the Vale", lostRoad, meeting)
mixed.fallbackTitle, mixed.titleRoute = "A shared history", true
Check(Book.SubjectWrite(owner, "mixed", mixed), "store a subject edition with independent evidence")
Check(Book.SubjectWrite(owner, "road only", Edition("A walk", lostRoad)), "store a road-only subject edition")
Check(ns.Journey.Delete(owner), "delete the selected character's road through Settings' operation")
Eq(Book.Get(owner, scope), nil, "the dependent dated edition is removed")
Eq(Book.SubjectGet(owner, "road only"), nil, "a subject manuscript made entirely of road facts is removed")
local remaining = Book.SubjectGet(owner, "mixed")
Eq(remaining.title, "A shared history", "a road-dependent heading falls back")
Eq(#remaining.parts[1].blocks, 0, "aged-out route evidence still loses its wording on explicit erasure")
Eq(remaining.parts[2].blocks[1], meeting.blocks[1], "the independent source and its original wording survive unchanged")
