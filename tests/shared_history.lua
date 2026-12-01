local T = ...
local ns = T.Boot(true)
local Eq, Check, mock = T.Eq, T.Check, T.mock
local Journey, History = ns.Journey, assert(ns.History)
local owner, other, friend = ns.ownGUID, "Player-9000-A1", "Player-9000-B2"
local now = ns.Now()
local route = Journey.Begin(owner, now - 500, 10, 1412)
local elsewhere = Journey.Begin(other, now - 500, 12, 1412)
local grass = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks" }
local function Add(domain, row, where)
    return Journey.Append(route, domain, row, where or grass)
end
local function Query(options, me)
    return History.Query(me or owner, options)
end

T.Section("one typed timeline and exact source joins")
local questA = Add("questEpisodes", { t = now - 400, questID = 901, cycle = 21,
    state = "accepted", title = "The Empty Campsite", subZone = "Red Rocks" })
local questB = Add("questEpisodes", { t = now - 390, questID = 901, cycle = 22,
    state = "turnedIn", title = "The Empty Campsite" })
local rival = Journey.Append(elsewhere, "questEpisodes", { t = now - 350, questID = 901, cycle = 21,
    state = "turnedIn", title = "The Empty Campsite" }, grass)
local gathered = Add("gathering", { t = now - 260, skill = "herbalism", npcID = 23,
    yield = {{ itemID = 99 }} })
local made = Add("workmanship", { t = now - 200, kind = "craft", recipeID = 45, itemID = 101,
    itemGUID = "Item-1-AA", profession = "First Aid" })
local sameType = Add("workmanship", { t = now - 190, kind = "craft", recipeID = 45, itemID = 101,
    itemGUID = "Item-1-BB", profession = "First Aid" })
local tame1 = Add("tames", { t = now - 170, npcID = 250, beast = "Wolf" })
local tame2 = Add("tames", { t = now - 155, npcID = 250, beast = "Wolf" })
local reputation = Add("reputationChanges", { t = now - 100, factionID = 68, title = "A Faction" })
local cap = Add("skillCaps", { t = now - 95, skillLine = 129, name = "First Aid", rank = 75 })
Journey.Level(route, 15, now - 96, grass)
local level = route.levels[15]
local visit = ns.Instances.New({ me = owner, instanceID = 777, name = "A Cave", instanceType = "party",
    startedAt = now - 300, endedAt = now - 140, members = {{ guid = friend, joined = now - 230, left = now - 170 }},
    spans = {{ from = now - 300, to = now - 275 }, { from = now - 250, to = now - 140 }},
    pulls = {{ id = 31, name = "The Keeper" }} })
local rivalVisit = ns.Instances.New({ me = other, instanceID = 777, startedAt = now - 280,
    endedAt = now - 130, members = {{ guid = friend }} })
local match = ns.Matches.New({ me = owner, startedAt = now - 130, endedAt = now - 70, map = 1459,
    players = {} })
local together = ns.Sessions.New({ me = owner, startedAt = now - 250, endedAt = now - 220, source = "group",
    participants = { [friend] = { since = now - 243, last = now - 221, seconds = 10 } } })
local deathID = ns.NewJourneyID()
local death = { id = deathID, t = now - 265, npcID = 23, mapID = grass.mapID, killerGUID = friend }
route.deathHistory = { [date("%Y-%m-%d", death.t)] = { death } }
local card = Add("deaths", { t = death.t, deathID = death.id, npcID = death.npcID })
ns.Touch()

local refA = History.Ref(questA)
Eq(History.Resolve(owner, refA).record, questA, "exact route reference points to the authoritative record")
Eq(History.Resolve(other, refA), nil, "route reference does not cross owner scope")
Eq(History.Resolve(owner, History.Ref(rival)), nil, "another owner's reference does not resolve here")
Eq(#Query({ subject = { kind = "quest", id = 901 } }).rows, 2, "quest type has both undertakings")
local cycle = Query({ subject = { kind = "quest", id = 901, cycle = 21 } })
Eq(#cycle.rows, 1, "quest cycle is narrower than same-title quest definition")
Eq(cycle.rows[1].record, questA, "cycle binds the actual row")
Check(History.SubjectKey({ kind = "quest", id = 901, cycle = 9007199254740900 })
    ~= History.SubjectKey({ kind = "quest", id = 901, cycle = 9007199254740901 }),
    "exact numeric cycle keys remain distinct near the persisted identifier limit")
Eq(Query({ subject = { kind = "place", id = grass.mapID, subZone = "Red Rocks" } }).rows[1].record, questA,
    "exact map and subzone resolve the event")
Eq(#Query({ subject = { kind = "item", id = 101 } }).rows, 2, "type includes both copies")
Eq(Query({ subject = { kind = "itemCopy", id = "Item-1-BB" } }).rows[1].record, sameType,
    "copy lookup does not conflate two items of the same type")
Eq(Query({ subject = { kind = "profession", id = "herbalism" } }).rows[1].record, gathered, "profession membership")
Eq(Query({ subject = { kind = "profession", id = "skillLine:129" } }).rows[1].record, cap,
    "skill line links caps without guessing from a localized display name")
Eq(Query({ subject = { kind = "recipe", id = 45 } }).rows[1].record, made, "recipe membership")
Eq(Query({ subject = { kind = "faction", id = 68 } }).rows[1].record, reputation, "faction ID membership")
Eq(Query({ domain = "levels" }).rows[1].record, level, "native sparse level records retain their authoritative source")
Eq(Query({ domain = "levels" }).rows[1].level, 15, "level is read from its exact route key")
Eq(History.Resolve(owner, History.Ref(level)).level, 15, "a level heading can repair by the same exact source")
Eq(Query({ subject = { kind = "companion", id = "tame:" .. tame1.diaryRecordID } }).rows[1].record, tame1,
    "tame occurrence is independently addressable")
Eq(#Query({ subject = { kind = "creature", id = 250 }, domain = "tames" }).rows, 2, "species shares no companion identity")
Eq(Query({ subject = { kind = "companion", id = "tame:" .. tame2.diaryRecordID } }).rows[1].record, tame2,
    "second same-species tame is separately indexed")
Eq(History.Resolve(owner, History.Ref(visit, "visits")).record, visit, "old visit reference resolves")
Eq(History.Resolve(other, History.Ref(visit, "visits")), nil, "visit reference cannot cross ownership")
Eq(History.Resolve(owner, History.Ref(rivalVisit, "visits")), nil, "rival visit stays apart")
Eq(History.Resolve(owner, History.Ref(match, "matches")).record, match, "old match reference resolves")
Eq(History.Resolve(owner, History.Ref(together, "sessions")).record, together, "session reference resolves")
Eq(History.ContextRecords(owner).visits[1], visit, "context returns only the owner's canonical visit")
Eq(History.ContextRecords(other).visits[1], rivalVisit, "other context matches the other visit")
local interior = Query({ domain = "visits", from = now - 210, to = now - 189 })
Eq(interior.rows[1].record, visit, "a visit overlaps the window even when starting earlier")
Eq(Query({ domain = "visits", from = now - 140, to = now - 120 }).rows[1], nil, "upper visit boundary is exclusive")
Eq(Query({ domain = "visits", from = now - 275, to = now - 250 }).rows[1], nil,
    "the interval between observed visit spans cannot establish inside presence")
Eq(Query({ domain = "visits", from = now - 220, to = now - 200 }, other).rows[1], nil,
    "legacy visit endpoints alone cannot establish an observed inside interval")
local person = { kind = "person", id = friend }
local personVisit = Query({ domain = "visits", subject = person }).rows[1]
Eq(personVisit.at, now - 230, "person history starts the visit association at their recorded join")
Eq(History.SubjectRow(History.Resolve(owner, personVisit.ref), person).at, personVisit.at,
    "saved subject block repairs using the same association time as a fresh query")
Eq(Query({ domain = "visits", subject = person, role = "member_in_scope" }).rows[1].record, visit,
    "recorded group membership is independently selectable")
Eq(#Query({ domain = "visits", subject = person, role = "direct_contributor" }).rows, 0,
    "roster membership is not direct participation")
Eq(#Query({ domain = "visits", subject = person, from = now - 290, to = now - 240 }).rows, 0,
    "person history does not place a late-arriving member at the visit's start")
Eq(#Query({ domain = "visits", subject = person, from = now - 220, to = now - 180 }).rows, 0,
    "older visit joins and departures do not establish continuous presence")
Eq(Query({ domain = "visits", subject = person }, other).rows[1].precision, "membership",
    "legacy untimed members remain discoverable without asserting join time")
Eq(Query({ domain = "sessions", subject = person }).rows[1].at, now - 243,
    "social session association uses its own participant record")
Eq(#Query({ domain = "sessions", subject = person, from = now - 221, to = now - 220 }).rows, 1,
    "exact last observed participant time matches without filling its gaps")
Eq(Query({ subject = { kind = "creature", id = "encounter:777:31" } }).rows[1].record, visit,
    "boss encounter is a stable definition distinct from raw name")
Eq(Query({ domain = "deathHistory" }).rows[1].record, death, "one durable death row enters history")
Eq(History.RefFor(owner, death), "d:" .. deathID, "durable death resolves by the canonical row")
Eq(#Query({ domain = "deaths" }).rows, 0, "the matching bounded death card does not duplicate the count")
Eq(History.Resolve(owner, History.Ref(card)).record, card, "legacy publication can still resolve the exact death card")
card.custom = { hidden = true }
Journey.Touch()
Eq(#Query({ domain = "deathHistory" }).rows, 0, "hide propagates to the exact durable death counterpart")
Check(History.Resolve(owner, History.Ref(card)).hidden, "repair can detect a hidden exact source")

local openVisit = ns.Instances.New({ me = owner, instanceID = 999, startedAt = now - 20,
    spans = {{ from = now - 20, observedAt = now - 16 }} })
ns.Touch()
Eq(Query({ domain = "visits", from = now - 15, to = now }).rows[1], nil,
    "open visit coverage does not reach beyond the last observed checkpoint")
ns.Instances.Observe(openVisit, now - 10)
Eq(Query({ domain = "visits", from = now - 10, to = now - 9 }).rows[1].record, openVisit,
    "a new checkpoint updates the already queried range")
ns.db.meta.openVisit = openVisit.id
ns.Instances.Close(now)
Eq(Query({ domain = "visits", from = now - 10, to = now - 9 }).rows[1], nil,
    "dropping a doorway-only visit also invalidates its indexed range")

T.Section("scoped archives, alias collisions, and authored relationships")
local droppedID, unownedID = ns.NewJourneyID(), ns.NewJourneyID()
local creature = { time = now - 89, me = owner, kind = "corpse", diaryRecordID = ns.NewJourneyID(),
    mergedRecordIDs = { droppedID } }
local linked = { time = now - 92, kind = "pulled", visitID = visit.id, mergedRecordIDs = { unownedID } }
local accountOnly = { time = now - 85, kind = "killed" }
ns.history.creatureHistory.profiles[23] = { npcID = 23, name = "Keeper", encounters = { linked, creature, accountOnly } }
local alias = ("r:%.0f"):format(droppedID)
local legacyAlias = ("r:%.0f"):format(unownedID)
ns.Fire("SD_CREATURE_HISTORY_CHANGED", 23)
Eq(#Query({ domain = "creatures" }).rows, 2, "exact visit ownership admits the legacy pull, account-wide sighting stays unassigned")
Eq(History.Resolve(owner, alias).record, creature, "owned merged occurrence resolves as one surviving exact row")
Eq(History.Resolve(other, alias), nil, "merged alias is owner-local")
Eq(History.Resolve(owner, legacyAlias), nil, "untagged imported alias has no proven owner")
local aliasCollision = Add("questEpisodes", { t = now - 82, questID = 123, state = "accepted" })
aliasCollision.diaryRecordID = droppedID
Journey.Touch()
Eq(History.Resolve(owner, alias), nil, "one alias cannot retarget an independently recorded occurrence")
Eq(History.RefFor(owner, aliasCollision), nil, "reverse lookup cannot assign an ambiguous source")
Eq(History.Resolve(owner, History.Ref(creature)).record, creature, "canonical survivor still resolves despite bad alias")

local observedGUID = "Player-9000-C3"
ns.Diary.Add(observedGUID)
local gear = { me = owner, diaryRecordID = ns.NewJourneyID(), firstSeen = now - 80, lastSeen = now - 60,
    items = { [1] = { link = "|Hitem:424:0|h[Old Hat]|h" } } }
local oldGear = { firstSeen = now - 90, lastSeen = now - 90, items = gear.items }
ns.history.gearHistory[observedGUID] = { oldGear, gear }
ns.Fire("SD_GEAR_CHANGED", observedGUID)
Eq(#Query({ domain = "gearHistory" }).rows, 1, "observer-less legacy snapshot stays outside an owner's history")
local equipment = Query({ domain = "gearHistory", subject = { kind = "item", id = 424 } }).rows[1]
Eq(equipment.record, gear, "recorded gear item links to its existing observation")
Eq(equipment.counterpart, observedGUID, "the observed player is the wearer")
Eq(equipment.subjects[1].role, "observed", "associated player history keeps observation role")
Eq(equipment.subjects[2].role, "observed", "associated item history keeps observation role")
Eq(#Query({ domain = "gearHistory", from = now - 75, to = now - 70 }).rows, 0,
    "first and last sightings do not imply continuous use between them")
Eq(#Query({ domain = "gearHistory", from = now - 60, to = now - 59 }).rows, 1,
    "point query includes exact reconfirmation")

local at = now - 60
local _, sighting = ns.Sightings.Record(observedGUID, { source = "plate" }, grass, at)
local strangers = "Player-9000-D4"
ns.Sightings.Record(strangers, { source = "plate" }, grass, at)
ns.history.sightings[observedGUID][#ns.history.sightings[observedGUID] + 1] = { me = other, time = now - 50 }
local sighted = Query({ domain = "sightings" }).rows[1]
Eq(sighted.record, sighting, "pinned sighting uses its exact owned observation")
Eq(sighted.ref, nil, "existing sightings have no durable occurrence ID")
Eq(#Query({ domain = "sightings" }).rows, 1, "unkept and other-owner sightings are excluded")
Eq(#Query({ subject = { kind = "person", id = observedGUID }, role = "observed", from = at }).rows, 1,
    "a person's default history keeps intentional gear inspection without passive sightings")
Eq(#History.Subjects(owner, { kind = "person", from = at + 1 }), 0,
    "passive evidence does not add a person to the subject index")
local sightingsRevision = ns.seenVersion
ns.Sightings.Record(observedGUID, { source = "plate" }, grass, at + 30)
Check(ns.seenVersion > sightingsRevision, "reconfirmation refreshes owner-scoped sightings projections")
Eq(#Query({ domain = "sightings", from = at + 30, to = at + 31 }).rows, 1,
    "last seen time is visible after an existing sighting renews")
Eq(#Query({ domain = "sightings", subject = { kind = "place", id = grass.mapID }, from = at + 30, to = at + 31 }).rows, 0,
    "reconfirmation does not extend the original place's location evidence")
ns.Sightings.DeleteAll()
Eq(#Query({ domain = "sightings" }).rows, 0, "delete sightings evicts an already-cached projection")

local memories = ns.JournalMemories
Eq(memories.SetNote(owner, now, grass.mapID, "I remembered the trail."), true, "create an authored place note")
Eq(memories.SetOutingNote(owner, now, now - 50, "I kept this outing."), true, "create an authored outing note")
Eq(memories.SetItemNote(owner, "Item-1-AA", now, "This was my first."), true, "create an exact copy note")
local place = Query({ domain = "dayMemories", from = now, to = now + 1,
    subject = { kind = "place", id = grass.mapID } }).rows[1]
Eq(place.record, memories.Get(owner, now, grass.mapID), "place note projects its original authored row")
Eq(place.precision, "day", "day note exposes date precision without asserting a moment")
Eq(place.ref, nil, "replaceable note storage keys do not become permanent source IDs")
Eq(Query({ domain = "outingMemories" }).rows[1].at, now - 50, "outing memory retains its existing timestamp anchor")
Eq(Query({ domain = "itemNotes", subject = { kind = "itemCopy", id = "Item-1-AA" } }).rows[1].record,
    memories.GetItemNote(owner, "Item-1-AA"), "owned note links only to the addressed copy")
Eq(#Query({ domain = "itemNotes", subject = { kind = "item", id = 101 } }).rows, 0,
    "item type is never inferred from note prose or another source")
Eq(#Query({ domain = "dayMemories" }, other).rows, 0, "owner-keyed authored note stays private")
Eq(#Query({ authored = true }).rows, 3, "an authored-only history reads the original memory scopes")
Eq(#Query({ authored = true }, other).rows, 0, "authored-only history stays private")

local encounter = { ref = "e:9999999", at = now - 200, mapID = grass.mapID }
Check(memories.SetEncounterNote(owner, encounter, "First impression."), "author an observation about one encounter")
local authoredEncounter = Query({ authored = true, domain = "encounterNotes" }).rows[1]
Eq(History.Resolve(owner, authoredEncounter.ref).record.note, "First impression.", "the exact note namespace resolves")
local erasedOwner, erasedRef
ns.On("SD_DIARY_VIEW_INVALIDATED", function(_, me, ref) erasedOwner, erasedRef = me, ref end)
Check(memories.SetEncounterNote(owner, encounter, ""), "delete the authored encounter note")
Eq(erasedOwner, owner, "deletion targets the original owner")
Eq(erasedRef, authoredEncounter.ref, "deletion invalidates the exact authored note instead of an unrelated outing")
Eq(History.Resolve(owner, authoredEncounter.ref), nil, "deleted note can't be reopened through a cached source")

T.Section("continuations, stale revisions, and conservative unknown coverage")
local options = { domain = "questEpisodes", to = now - 100, limit = 1 }
local page = Query(options)
Eq(page.status, "pending", "a full page has an explicit continuation")
Eq(page.coverage, "unknown", "retained records do not prove uninterrupted observation")
Eq(page.rows[1].record, questA, "order starts at the earlier source")
Eq(Query({ domain = "questEpisodes", asKnownAt = page.revision }).status, "complete",
    "an explicit available snapshot is queryable")
options.cursor = page.cursor
local second = Query(options)
Eq(second.status, "complete", "second page finishes the bounded query")
Eq(second.rows[1].record, questB, "second page resumes after the first")
Eq(Query(options, other).status, "stale", "opaque cursor cannot be reused for another owner")
Eq(Query({ domain = "unknownField" }).status, "unavailable", "unregistered family is unavailable")
Eq(Query({ subject = { kind = "person", id = "Bram" } }).status, "unavailable", "display name is not identity")
Eq(Query({ role = "member_in_scope" }).status, "unavailable", "a role selector must state its subject")
local subjectList = History.Subjects(owner, { kind = "quest", to = now - 100 })
Eq(#subjectList, 3, "type and both cycles discovered from retained rows")
local lookup = History.Resolver(owner)
local late = Add("questEpisodes", { t = now - 205, questID = 901, cycle = 22, state = "progress" })
Eq(Query(options).status, "stale", "a changed revision cannot silently resume an old result")
local beforeLate = Query({ domain = "questEpisodes", asKnownAt = page.revision })
Eq(beforeLate.status, "complete", "an explicitly known historical revision stays available")
Eq(beforeLate.scope, "durable", "a historical result is labelled as stable factual history")
Eq(#beforeLate.rows, 2, "late discovery does not appear at the earlier knowledge boundary")
Eq(Query({ domain = "questEpisodes", asKnownAt = 1 }).reason, "knowledgeRevisionUnavailable",
    "an unsupported historic revision cannot silently yield current facts")
Eq(lookup(History.Ref(late)).record, late, "existing resolver refreshes after a write")

T.Section("interactive browsing projects its scope without claiming a durable checkpoint")
local originalTitle = questA.title
local priorWatermark = ns.HistoryRevisions.Current(owner)
questA.title = "A correction outside today's window"
Journey.Touch()
local recent = { checkpoint = false, domain = "questEpisodes", from = now - 391, to = now - 389 }
local browse = Query(recent)
Eq(browse.rows[1].record, questB, "a cold live read returns the requested canonical record")
Eq(#browse.rows, 1, "only in-window quest records enter the list")
Eq(browse.revision, nil, "the read-only lookup does not advertise an unreconciled archive watermark")
Eq(ns.HistoryRevisions.Current(owner), priorWatermark, "opening the live book does not rewrite durable facts")
Eq(History.ResolveAt(owner, refA, priorWatermark).record.title, originalTitle, "the old watermark remains literal")
local required = Query({ domain = recent.domain, from = recent.from, to = recent.to })
Eq(History.ResolveAt(owner, refA, required.revision).record.title, questA.title,
    "an explicit checkpoint still reconciles out-of-scope facts")
questA.title = originalTitle
Journey.Touch()

local liveOptions = { checkpoint = false, domain = "questEpisodes", limit = 1 }
local liveFirst = Query(liveOptions)
Eq(liveFirst.status, "pending", "the scoped view can return a bounded first page")
Query({ checkpoint = false, domain = "visits" })
liveOptions.cursor = liveFirst.cursor
Eq(Query(liveOptions).rows[1].record, questB, "a second view does not discard a paused live cursor")
Eq(Query(liveOptions, other).status, "stale", "a scoped cursor cannot cross ownership")
Journey.Touch()
Eq(Query(liveOptions).status, "stale", "new capture invalidates a scoped cursor")
Eq(Query({ checkpoint = false, domain = "visits", from = now - 210, to = now - 189 }).rows[1].record, visit,
    "scoped time lookup includes visits spanning the lower bound")
Eq(#Query({ checkpoint = false, domain = "visits", from = now - 275, to = now - 250 }).rows, 0,
    "scoped time lookup excludes an unobserved gap")
local scopedSession = ns.Sessions.New({ me = owner, startedAt = now - 75, endedAt = now - 50, source = "group",
    participants = { [observedGUID] = { since = now - 73, last = now - 57 } } })
local observedSession = Query({ checkpoint = false, domain = "sessions", subject = { kind = "person", id = observedGUID },
    role = "member_in_scope", from = now - 57, to = now - 56 }).rows[1]
Check(observedSession and observedSession.record == scopedSession, "the projected participant endpoint remains discoverable")
Eq(Query({ checkpoint = false, authored = true, domain = "itemNotes",
    subject = { kind = "itemCopy", id = "Item-1-AA" } }).rows[1].record,
    memories.GetItemNote(owner, "Item-1-AA"), "browsing preserves the original owned authored entry")

T.Section("contact policy, expired evidence, and ambiguous source IDs")
local incoming = ns.Interactions.Add(friend, "whisper_in", { time = now - 5, where = grass,
    readableContact = true })
local passive = ns.Interactions.Add(friend, "party", { time = now - 4, where = grass })
local exchange = ns.Interactions.Add(friend, "trade", { time = now - 3, where = grass,
    context = { tradeId = 71, given = {{ link = "item:99" }} } })
Eq(#Query({ domain = "interactions" }).rows, 2, "unkept player history includes direct admitted contact only")
Eq(Query({ domain = "interactions" }).rows[1].record, incoming, "known incoming contact retained")
Eq(Query({ domain = "interactions" }).rows[1].ref, nil, "legacy contact without stable ID cannot earn a persisted link")
Eq(History.Resolve(owner, History.Ref(exchange, "interactions")).record, exchange, "stable trade resolves")
Eq(History.RefFor(owner, exchange), "trade:71", "dated trade uses an exact canonical receipt reference")
Check(passive ~= incoming, "passive row was stored for its own buffer")
ns.Interactions.Remove(friend, incoming)
Eq(#Query({ domain = "interactions" }).rows, 1, "corrected unpinned contact is removed from a warm index")
exchange.context.given[1].slot = 1
ns.TouchSeen()
local leg = History.TradeLineRef(exchange, "given", 1)
Eq(History.Resolve(owner, leg).record, exchange.context.given[1], "a directional leg has its own exact source")
local duplicateTrade = ns.Interactions.Add(friend, "trade", { time = now - 1, where = grass,
    context = { tradeId = 71, given = {{ link = "item:999", slot = 3 }} } })
Eq(History.Resolve(owner, leg), nil, "a receipt leg cannot resolve through an ambiguous transaction ID")
ns.Interactions.Remove(friend, duplicateTrade)
Eq(History.Resolve(owner, leg).record, exchange.context.given[1], "removing conflicting evidence restores the exact leg")
local point = mock.now
mock.now = now + ns.BufferDays() * ns.DAY + 1
Eq(#Query({ domain = "interactions" }).rows, 0, "an expired direct contact is hidden without waiting for relog")
mock.now = point
History.Invalidate()
ns.ForgetEverywhere(friend)
Eq(History.Resolve(owner, History.Ref(exchange, "interactions")), nil, "forgotten trade does not resolve from a cached index")
Eq(History.Resolve(owner, leg), nil, "the forgotten trade's exact leg cannot be reopened")
Eq(#Query({ subject = { kind = "person", id = friend }}).rows, 0, "forget removes associations across authoritative domains")

local malformed = Add("questEpisodes", { t = now - 50, questID = 104, cycle = 30, state = "accepted" })
malformed.diaryRecordID = questA.diaryRecordID
Journey.Touch()
Eq(History.Resolve(owner, refA), nil, "ambiguous candidate IDs cannot identify an exact source")
local equalTime = Query({ domain = "questEpisodes" }).rows
Check(equalTime[1] and equalTime[1].ref == nil, "malformed retained rows are still readable without pretending exact links")
local scopedConflict = Query({ checkpoint = false, domain = "questEpisodes", from = questA.t, to = questA.t + 1 }).rows[1]
Check(scopedConflict and scopedConflict.record == questA and scopedConflict.ref == nil,
    "a conflicting id outside the browse window still prevents the same exact reference")
local domains = {}
for _, domain in ipairs(History.Domains()) do domains[domain.key] = domain.source end
for domain in pairs(Journey.LISTS) do Eq(domains[domain], "journey", "registered domain in the catalogue") end

T.Section("bounded traversal cannot turn an incomplete search into a complete absence")
for i = 1, 1001 do
    Add("workmanship", { t = now + i, kind = "craft", itemID = 333 })
end
local bounded = { subject = { kind = "item", id = 333 }, domain = "upgrades" }
local emptyPage = Query(bounded)
Eq(#emptyPage.rows, 0, "no matching upgrade has been reached on this page")
Eq(emptyPage.status, "pending", "exhausting examined rows does not mean the domain was exhausted")
bounded.cursor = emptyPage.cursor
Eq(Query(bounded).status, "complete", "the continuation exhausts the retained search")

T.Section("durable knowledge keeps corrections, scopes, and exact private erasure separate")
local old = Add("questEpisodes", { t = now - 120, questID = 701, state = "accepted", title = "The Northern Path" })
local exact = History.Ref(old)
local oldVersion, oldPoint = History.Version(owner, exact)
Check(oldVersion and oldPoint, "a tracked exact fact obtains durable version and knowledge identities")
local oldLive = History.ResolveAt(owner, exact, oldPoint)
Eq(oldLive.record.title, "The Northern Path", "the initial observation opens at its knowledge boundary")
oldLive.record.title = "tampered projection"
Eq(History.ResolveAt(owner, exact, oldPoint).record.title, "The Northern Path", "historical query rows are detached")
old.title = "The Southern Path"
local amended = History.RecordRevision(owner, old, "questEpisodes")
Check(amended and amended ~= oldPoint, "a direct correction creates a new knowledge revision")
Eq(History.RecordRevision(owner, old, "questEpisodes"), amended, "duplicate delivery does not mint another revision")
Eq(History.ResolveAt(owner, exact, oldPoint).knownUntil, amended, "the old interval has an exclusive terminal revision")
Eq(History.ResolveAt(owner, exact, amended).record.title, "The Southern Path", "correction is visible only at its boundary")
Eq(History.ResolveAt(other, exact, oldPoint), nil, "a durable knowledge token cannot cross owner scope")
local narrow = { asKnownAt = oldPoint, domain = "questEpisodes", subject = { kind = "quest", id = 701 },
    from = now - 121, to = now - 119 }
local projection = Query(narrow)
Eq(projection.status, "complete", "a date-and-subject projection exhausts the exact old scope")
Eq(#projection.rows, 1, "the scope projects only its matching old occurrence")
Eq(projection.rows[1].knownFrom, oldVersion, "paged historical rows resolve the same revision token as a point lookup")
Eq(projection.rows[1].knownUntil, amended, "paged historical rows keep the same exclusive revision bound")
projection.rows[1].record.title = "changed by the caller"
Eq(Query(narrow).rows[1].record.title, "The Northern Path", "a warmed projection never exposes the saved record object")
local persistedTrade = ns.Interactions.Add(observedGUID, "trade", { time = now - 1, where = grass,
    context = { tradeId = 213, given = {{ link = "item:899", slot = 1, count = 1 }} } })
local tradeRef = History.Ref(persistedTrade, "interactions")
local oldLeg = History.TradeLineRef(persistedTrade, "given", 1)
local _, tradePoint = History.Version(owner, oldLeg)
Check(tradePoint and History.ResolveAt(owner, oldLeg, tradePoint), "the pinned outgoing receipt leg has its own historical payload")
Check(History.EraseRevision(owner, tradeRef), "deliberate erasure removes the transaction and its legs")
Check(History.IsErased(owner, oldLeg), "the alias inherits the exact parent tombstone")
Eq(History.ResolveAt(owner, oldLeg, tradePoint), nil, "the old watermark cannot bypass erasure")
Eq(History.Resolve(owner, oldLeg), nil, "the current lookup also honours a tombstone")
local privateMatch = ns.Matches.New({ me = owner, startedAt = now - 20, endedAt = now - 10,
    map = 1459, players = {}, pool = { "Unpinned score board name" }, killers = { "Unpinned combat name" } })
ns.Touch()
local matchRef = History.Ref(privateMatch, "matches")
local _, matchPoint = History.Version(owner, matchRef)
local matchSnapshot = assert(History.ResolveAt(owner, matchRef, matchPoint))
Eq(matchSnapshot.record.pool, nil, "private packed names remain outside durable history")
Eq(matchSnapshot.record.killers, nil, "unbound combat names remain outside durable history")
local sample = ns.Matches.New({ me = owner, startedAt = now - 21, endedAt = now - 18, map = 1459, test = true })
ns.Touch()
local sampleRef = History.Ref(sample, "matches")
local samplePoint = Query({ domain = "matches" }).revision
Check(History.Resolve(owner, sampleRef), "the staged sample remains available in the current view")
Eq(History.ResolveAt(owner, sampleRef, samplePoint), nil, "a staged sample never becomes durable knowledge")
ns.Matches.Remove(sample.id)
Eq(History.ResolveAt(owner, sampleRef, samplePoint), nil, "sample cleanup leaves no historical payload")
Eq(Query({ asKnownAt = oldPoint, authored = true }).status, "unavailable", "past personal notes are never resurrected")
local secretCompanion = "Player-9000-E5"
ns.Diary.Add(secretCompanion)
local retainedGroup = ns.Sessions.New({ me = owner, source = "group", startedAt = now - 17,
    endedAt = now - 15, participants = { [secretCompanion] = { since = now - 16 },
        [observedGUID] = { since = now - 16 } } })
ns.Touch()
local groupRef = History.Ref(retainedGroup, "sessions")
local _, groupPoint = History.Version(owner, groupRef)
Check(History.ResolveAt(owner, groupRef, groupPoint), "a kept participant can identify an archived factual association")
local scoped = { asKnownAt = groupPoint, subject = { kind = "person", id = secretCompanion }, role = "member_in_scope",
    domain = "sessions", from = now - 16, to = now - 15 }
local observation = Query(scoped)
Eq(#observation.rows, 1, "an old scoped session is searched at the participant's observed time")
Eq(observation.rows[1].at, now - 16, "the historical projection retains participant timing")
local paged = { asKnownAt = groupPoint, limit = 1 }
local firstHistorical = Query(paged)
Check(firstHistorical.cursor, "a broad historical reading can continue in pages")
Query({ asKnownAt = groupPoint, domain = "visits" })
paged.cursor = firstHistorical.cursor
local secondHistorical = Query(paged)
Check(secondHistorical.rows[1] and secondHistorical.rows[1].ref ~= firstHistorical.rows[1].ref,
    "another historical scope does not exhaust or repeat a paused cursor")
ns.ForgetEverywhere(secretCompanion)
Eq(Query(paged).status, "stale", "an erasure invalidates an older continuation")
Eq(#Query(scoped).rows, 0, "the historical posting cannot recover erased membership")
Eq(History.ResolveAt(owner, groupRef, groupPoint), nil, "Forget removes the association even from an older knowledge query")
Check(ns.HistoryRevisions.Status(owner, groupRef) == "redacted", "Forget replaces the private archive payload")
local survivingGroup = assert(History.Resolve(owner, groupRef))
Check(survivingGroup.record.participants[observedGUID] and not survivingGroup.record.participants[secretCompanion],
    "privacy redaction leaves the remaining independent association available")
ns.SaveDB()
ns.InitDB()
Eq(History.ResolveAt(owner, exact, oldPoint).record.title, "The Northern Path", "the original’s knowledge survives real save/load")
Eq(History.ResolveAt(owner, exact, amended).record.title, "The Southern Path", "the successor’s knowledge survives real save/load")
Check(History.IsErased(owner, oldLeg), "erasure survives real save/load")

T.Section("a cold checkpoint reconciles untouched legacy and nested facts across reload")
local checkpointRoute = Journey.For(owner)
local episodes = Journey.List(checkpointRoute, "questEpisodes")
local legacy = { t = now - 20, questID = 745, state = "accepted", title = "The Silver Trail",
    diaryRecordID = ns.NewJourneyID(), mapID = grass.mapID, objectives = { [3] = { count = 2, complete = false } } }
episodes[#episodes + 1] = legacy
Journey.Touch()
local legacyRef = History.Ref(legacy, "questEpisodes")
local scope = { domain = "questEpisodes", from = now - 122, to = now - 119, limit = 1 }
local initial = Query(scope).revision
local archived = assert(History.ResolveAt(owner, legacyRef, initial))
Eq(archived.knownFrom, initial, "a first checkpoint imports an exact legacy source outside the queried window")
Eq(archived.record.objectives[3].complete, false, "the archive distinguishes false from a missing field")

local objective = legacy.objectives[3]
objective.count, objective.complete = 0, nil
Journey.Touch()
History.Invalidate()
local corrected = Query(scope).revision
Check(corrected ~= initial, "an in-place legacy correction advances a cold checkpoint")
Eq(Query(scope).revision, corrected, "an unchanged repeat keeps the corrected watermark")
local earlier = assert(History.ResolveAt(owner, legacyRef, initial))
local later = assert(History.ResolveAt(owner, legacyRef, corrected))
Eq(earlier.record.objectives[3].count, 2, "the original nested value is preserved")
Eq(earlier.knownUntil, corrected, "the corrected checkpoint closes the old interval")
Eq(later.record.objectives[3].count, 0, "the corrected value is preserved, including zero")
Eq(later.record.objectives[3].complete, nil, "the removed nested field is absent at the successor")

episodes[#episodes] = nil
Journey.Touch()
local withdrawn = Query(scope).revision
Check(withdrawn ~= corrected, "a missing live source moves the watermark")
ns.SaveDB()
ns.InitDB()
Eq(Query(scope).revision, withdrawn, "a cold checkpoint after reopen preserves the settled watermark")
Eq(History.ResolveAt(owner, legacyRef, withdrawn), nil, "a withdrawn fact stays absent after reopen")
local reopenedOld = assert(History.ResolveAt(owner, legacyRef, initial))
local reopenedCorrection = assert(History.ResolveAt(owner, legacyRef, corrected))
Eq(reopenedOld.record.objectives[3].complete, false, "the original sparse value survives save and reopen")
Eq(reopenedCorrection.record.objectives[3].count, 0, "the corrected nested value survives save and reopen")
Eq(reopenedCorrection.knownUntil, withdrawn, "the successor's withdrawal boundary survives save and reopen")

T.Section("exact list changes preserve checkpoints and invalidate live continuations")
local reopenedRoute = Journey.For(owner)
local view = { domain = "questEpisodes", from = now - 401, limit = 1 }
local settled = Query(view)
Check(settled.cursor, "the reader has a paused checkpoint page")
local addition = Journey.Append(reopenedRoute, "questEpisodes", { t = now - 401, questID = 750, state = "accepted",
    title = "An Earlier Page" }, grass)
local additionRef = History.Ref(addition)
view.cursor = settled.cursor
Eq(Query(view).status, "stale", "an exact append invalidates a paused live continuation")
view.cursor = nil
local updated = Query(view)
Eq(updated.rows[1].record, addition, "a bounded read finds the late insert before older postings")
Eq(History.Resolve(owner, additionRef).record, addition, "the resolver sees the appended source")
Eq(History.ResolveAt(owner, additionRef, settled.revision), nil, "the earlier watermark does not include the append")
Eq(History.ResolveAt(owner, additionRef, updated.revision).knownFrom, updated.revision,
    "the new watermark includes the append at its original capture revision")

local liveQuest = assert(History.Resolve(owner, exact)).record
liveQuest.title = "A Broad Edit"
Journey.Touch()
Journey.Append(reopenedRoute, "questEpisodes", { t = now - 12, questID = 751, state = "accepted" }, grass)
local mixedPoint = Query(view).revision
Eq(History.ResolveAt(owner, exact, mixedPoint).record.title, "A Broad Edit",
    "a later trusted append does not mask an earlier out-of-window broad change")

local craft = Journey.Append(reopenedRoute, "workmanship", { t = now - 11, kind = "craft", recipeID = 46,
    itemID = 102, itemGUID = "Item-1-CC", profession = "First Aid" }, grass)
local wearBefore = Query(view).revision
ns.Workmanship.Wear(reopenedRoute, craft.itemGUID, 19, now - 10)
local wearAfter = Query(view).revision
local craftRef = History.Ref(craft)
Eq(History.ResolveAt(owner, craftRef, wearBefore).record.wear, nil, "a trusted revision leaves the original payload intact")
Eq(History.ResolveAt(owner, craftRef, wearAfter).record.wear.level, 19, "the checkpoint includes an exact in-place wear correction")

local cap = Journey.T.campfires
Journey.T.campfires = 1
local earlierFire = Journey.Append(reopenedRoute, "campfires", { t = now - 9 }, grass)
local fireBefore = Query(view).revision
local fireRef = History.Ref(earlierFire)
Journey.Append(reopenedRoute, "campfires", { t = now - 8 }, grass)
local fireAfter = Query(view).revision
Journey.T.campfires = cap
Check(History.ResolveAt(owner, fireRef, fireBefore), "the older campfire was retained at its original checkpoint")
Eq(History.ResolveAt(owner, fireRef, fireAfter), nil, "a capped append also reconciles the trimmed source")

local expiryEdge = ns.Cutoff(mock.now, ns.BufferDays())
local invite = Journey.Append(reopenedRoute, "chapterEvidence", { t = expiryEdge, kind = "invite",
    guid = "Player-9000-4444" }, grass)
local inviteRef, inviteBefore = History.Ref(invite), Query(view).revision
Check(History.ResolveAt(owner, inviteRef, inviteBefore), "an unpinned invitation remains retained through its cutoff")
mock.now = mock.now + 2
Journey.Append(reopenedRoute, "questEpisodes", { t = now, questID = 752, state = "accepted" }, grass)
Eq(History.ResolveAt(owner, inviteRef, Query(view).revision), nil,
    "an exact append does not keep an independently expired invitation in the checkpoint")

T.Section("large subject lists preserve exact membership and first observation")
local roster = {}
for i = 1, 10 do roster[i] = { guid = ("Player-9555-%04x"):format(i), joined = now + i } end
local repeated = roster[#roster].guid
roster[#roster + 1] = { guid = repeated, joined = now + 12 }
ns.Instances.New({ me = owner, instanceID = 1901, instanceType = "raid", startedAt = now,
    endedAt = now + 20, members = roster })
ns.Touch()
local membership = Query({ checkpoint = false, domain = "visits", role = "member_in_scope",
    subject = { kind = "person", id = repeated }, from = now, to = now + 20 }).rows[1]
Check(membership, "a member remains discoverable after a large row switches to keyed deduplication")
Eq(membership.at, now + 10, "the first observed membership time is kept")
local memberCount = 0
for _, subject in ipairs(membership.subjects) do
    if subject.kind == "person" then memberCount = memberCount + 1 end
end
Eq(memberCount, 10, "the repeated roster entry contributes only one typed person")
Eq(membership.subjects.seen, nil, "the reader receives only the subject list")

T.Section("reading many histories reuses the complete owner index")
History.Subjects(owner)
local visitList, sourceScans = Journey.List, 0
Journey.List = function(...)
    sourceScans = sourceScans + 1
    return visitList(...)
end
local questPage = Query({ checkpoint = false, subject = { kind = "quest", id = 750 }, from = now - 450, limit = 1 })
local rosterPage = Query({ checkpoint = false, subject = { kind = "person", id = repeated }, role = "member_in_scope",
    domain = "visits", from = now + 9, to = now + 20, limit = 1 })
Journey.List = visitList
Eq(questPage.rows[1].record.title, "An Earlier Page", "reusing the index returns the exact quest occurrence")
Eq(rosterPage.rows[1].at, now + 10, "reusing the index retains the member's own time and role")
Eq(questPage.revision, nil, "shared postings do not turn a read into a checkpoint")
Eq(sourceScans, 0, "multiple projected reads do not rescan the source lists once the owner index is ready")

local unnamedRouteRows = Journey.List(reopenedRoute, "questEpisodes")
unnamedRouteRows[#unnamedRouteRows + 1] = { t = now, questID = 753, state = "accepted", title = "Old Unnumbered Quest" }
Journey.Touch()
local transientScope = { checkpoint = false, domain = "questEpisodes", subject = { kind = "quest", id = 753 } }
local coldTransient = Query(transientScope).rows[1]
History.Invalidate()
History.Subjects(owner)
local warmTransient = Query(transientScope).rows[1]
Check(coldTransient and warmTransient and not coldTransient.ref and not warmTransient.ref,
    "an unnumbered legacy record remains a transient reading in both paths")
Eq(warmTransient.key, coldTransient.key, "warm postings preserve the scoped view key of a legacy reading")

ns.WipeData()
Eq(Query({ asKnownAt = oldPoint }).status, "unavailable", "a pre-wipe snapshot is never reused for a new diary")
Check(Query({}).revision ~= oldPoint, "the newly created diary has a separate epoch")
