local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for key, field in pairs(value) do out[key] = Copy(field) end
    return out
end

local function Legacy(book)
    local out = Copy(book)
    if out.graph then
        for _, group in pairs(out.graph) do
            if type(group) == "table" then
                for key, value in pairs(group) do out[key] = value end
            end
        end
        out.graph = nil
    end
    out.schema = 16
    return out
end

local function Open(account, character)
    mock.Reset()
    AdventurersDiaryDB, AdventurersDiaryCharDB = account, character
    local ns = T.Load(true)
    mock.SetUnit("player", T.F.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    return ns
end

local ns = T.Boot(true)
local owner, other, guid = ns.ownGUID, "Player-9000-AB", T.F.FRIEND.guid
local at = mock.now - 120
local where = { mapID = 1412, zone = "Mulgore", subZone = "Red Rocks" }
ns.Diary.Add(guid, { note = "Keep these exact words.", relationship = "Travel companion" })
local route = ns.Journey.Begin(owner, at - 10, 12, where.mapID)
local quest = ns.Journey.Append(route, "questEpisodes", {
    t = at, questID = 570, cycle = 3, state = "accepted", title = "The first title",
}, where)
local questRef = assert(ns.History.Ref(quest))
local _, oldPoint = ns.History.Version(owner, questRef)
quest.title = "The corrected title"
local newPoint = assert(ns.History.RecordRevision(owner, quest, "questEpisodes"))
local trade = ns.Interactions.Add(guid, "trade", { time = at + 5, where = where,
    context = { tradeId = 771, received = {{ link = "item:321", slot = 1, count = 2 }} } })
local receipt = assert(ns.History.TradeLineRef(trade, "received", 1))
local forgotten = ns.Interactions.Add(guid, "trade", { time = at + 6, where = where,
    context = { tradeId = 772, received = {{ link = "item:322", slot = 1, count = 1 }} } })
local forgottenRef = assert(ns.History.TradeLineRef(forgotten, "received", 1))
local _, forgottenPoint = ns.History.Version(owner, forgottenRef)
assert(ns.History.EraseRevision(owner, ns.History.Ref(forgotten, "interactions")))
local session = ns.Sessions.New({ me = owner, source = "group", startedAt = at + 7, endedAt = at + 18,
    participants = { [guid] = { since = at + 8, last = at + 17 } } })
ns.Sessions.New({ me = other, source = "group", startedAt = at + 7, endedAt = at + 18,
    participants = { [guid] = { since = at + 9, last = at + 17 } } })
ns.SaveDB()
local old = Legacy(AdventurersDiaryCharDB.data)
local oldRef = "death:8"
old.journalEncounterNotes = { [owner] = { [oldRef] = {
    ref = oldRef, id = 28, at = at, death = true, note = "I saw the ford.", card = true,
} } }
local inactive = Copy(old)
local account, character = { schema = 2, settings = {}, shared = inactive }, { schema = 2, data = old }

Section("schema 16 opens as the canonical graph without changing history identities")
ns = Open(account, character)
Check(not ns.dbReadOnly, "a valid previous diary opens")
Eq(character.data.schema, 20, "the old diary has passed through the graph migration")
local graph = assert(character.data.graph)
Eq(account.shared, inactive, "the inactive shared book waits for its own load")
Check(not inactive.graph and inactive.interactions, "the inactive book stays in its own original format")
Eq(character.data.interactions, nil, "the saved book has a single authoritative interaction store")
Eq(character.data.journey, nil, "routes now live with the other graph occurrences")
Eq(character.data.historyRevisions, nil, "versioned knowledge now lives inside the graph")
Eq(graph.relationships.diary[guid].relationship, "Travel companion", "the explicit relationship survives")
Eq(ns.Diary.Get(guid).note, "Keep these exact words.", "People reads the original authored content")
local oldNote = graph.annotations.journalEncounterNotes[owner][oldRef]
Eq(ns.JournalMemories.GetEncounterNote(owner, oldRef), oldNote, "the reader uses the migrated annotation")
Eq(ns.UI.Format.DatedNote(oldNote.note, oldNote.writtenAt, oldNote.at), "I saw the ford.",
    "a legacy note with unknown save time stays undated")
Eq(ns.History.ResolveAt(owner, questRef, oldPoint).record.title, "The first title", "old version token still resolves")
Eq(ns.History.ResolveAt(owner, questRef, newPoint).record.title, "The corrected title", "current checkpoint still resolves")
Eq(ns.History.ResolveAt(owner, forgottenRef, forgottenPoint), nil, "the prior erasure survives the migration")
Check(ns.History.IsErased(owner, forgottenRef), "the migrated trade line inherits its original tombstone")
Eq(ns.History.Resolve(owner, receipt).record, graph.relationships.interactions[guid][1].context.received[1],
    "the exact item read points to the canonical occurrence payload")
local person = { kind = "person", id = guid }
local q = { domain = "sessions", subject = person, role = "member_in_scope", checkpoint = false }
local mine = ns.History.Query(owner, q).rows
Eq(#mine, 1, "person postings stay owner scoped")
Eq(mine[1].record, graph.occurrences.sessions[session.id], "person posting points to the canonical occurrence")
Eq(mine[1].at, at + 8, "the original membership edge retains its effective time")
Eq(ns.History.Query(other, q).rows[1].at, at + 9, "another owner's relationship has its own effective time")

Section("new capture and direct reads use the same persisted graph after reload")
ns.ownGUID = owner
Check(ns.JournalMemories.SetEncounterNote(owner, oldNote, "I saw the other bank."), "edit a migrated note")
rawset(ns.db, "interactions", {})
local row = ns.Interactions.Add(guid, "trade", { time = at + 30, where = where,
    context = { tradeId = 773, received = {{ link = "item:323", slot = 1, count = 3 }} } })
local newReceipt = assert(ns.History.TradeLineRef(row, "received", 1))
local _, capturedAt = ns.History.Version(owner, newReceipt)
Eq(ns.Interactions.For(guid)[3], row, "direct People data sees new graph capture")
Eq(ns.History.Resolve(owner, newReceipt).record, row.context.received[1],
    "canonical reference sees the same new capture")
ns.SaveDB()
local savedAccount, savedCharacter = Copy(account), Copy(character)
ns = Open(savedAccount, savedCharacter)
local reopened = ns.JournalMemories.GetEncounterNote(owner, oldRef)
Check(reopened.at == at and reopened.id == 28 and reopened.card and reopened.note == "I saw the other bank."
    and reopened.writtenAt == mock.now, "the edited legacy note restores its identity, event, words and save time")
Eq(ns.History.ResolveAt(owner, newReceipt, capturedAt).record.count, 3, "new history survives a save and reload")
Eq(ns.History.Resolve(owner, newReceipt).record.count, 3, "live read survives a save and reload")
Eq(ns.History.ResolveAt(owner, questRef, oldPoint).record.title, "The first title", "the earlier checkpoint stays addressable")
Eq(savedCharacter.data.interactions, nil, "a save never recreates the legacy records")
savedAccount.settings.shareDiary = true
ns = Open(savedAccount, savedCharacter)
Check(ns.diaryShared and savedAccount.shared.schema == 20, "the shared book migrates when selected")
Eq(ns.History.Resolve(owner, newReceipt), nil, "private capture is absent from the shared graph")
local sharedRef = ns.History.Query(owner, q).rows[1].ref
Eq(sharedRef, mine[1].ref, "the shared book preserves its own original records")

Section("incomplete or ambiguous graph roots fail closed")
local damaged = Copy(savedCharacter)
damaged.data.graph.occurrences = nil
local damageAccount = Copy(savedAccount)
damageAccount.settings.shareDiary = false
ns = Open(damageAccount, damaged)
Check(ns.dbReadOnly and ns.dbMigrationFailed, "a missing occurrence partition cannot become empty history")
ns.SaveDB()
Eq(damaged.data.graph.occurrences, nil, "a failed load never writes the broken candidate")
local conflict = Copy(savedCharacter)
conflict.data.interactions = { [guid] = { { time = at, type = "trade" } } }
ns = Open(damageAccount, conflict)
Check(ns.dbReadOnly and ns.dbMigrationFailed, "conflicting legacy and graph data is rejected")
