local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local SELF = T.F.SELF

local function Copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = Copy(item) end
    return result
end

local function Same(left, right)
    if type(left) ~= type(right) then return false end
    if type(left) ~= "table" then return left == right end
    for key, value in pairs(left) do
        if not Same(value, right[key]) then return false end
    end
    for key in pairs(right) do
        if left[key] == nil then return false end
    end
    return true
end

local function LegacyLayout(book, schema)
    local graph = book.graph
    for _, partition in ipairs({ "entities", "relationships", "occurrences", "annotations", "revisions" }) do
        for key, value in pairs(graph[partition] or {}) do book[key] = value end
    end
    book.graph, book.schema = nil, schema
    if schema < 12 then book.historyFormat = nil end
    if schema < 14 then book.historyRevisions = nil end
end

-- A portable stand-in for the six native calls. Tokens represent separately
-- cloned CBOR values and byte strings. Neither contains live Lua references.
local function Codec()
    local values, compressed, encoded = {}, {}, {}
    return {
        SerializeCBOR = function(value)
            local token = ("cbor/%d/"):format(#values + 1) .. string.rep("x", 1024)
            values[#values + 1] = { token = token, value = Copy(value) }
            return token
        end,
        DeserializeCBOR = function(token)
            local entry = values[tonumber(token:match("^cbor/(%d+)/")) or 0]
            if entry and entry.token == token then return Copy(entry.value) end
        end,
        CompressString = function(bytes, method, level)
            assert(method == 1 and level == 1)
            local token = tostring(#compressed + 1)
            compressed[#compressed + 1] = bytes
            return token
        end,
        DecompressString = function(token, method)
            assert(method == 1)
            return compressed[tonumber(token) or 0]
        end,
        EncodeBase64 = function(token)
            local index = #encoded + 1
            encoded[index] = token
            return ("T%07d"):format(index)
        end,
        DecodeBase64 = function(payload)
            return encoded[tonumber(payload:match("^T(%d+)$")) or 0]
        end,
    }
end

local function Guid(index)
    return ("Player-4620-%08X"):format(index)
end

local function Book(count)
    local book = { schema = 8, characters = {}, sightings = {}, notes = { [9] = { text = "Keep this note", about = {} } },
        format = "unrelated field" }
    local now = 1763850000
    for i = 1, count do
        local guid = Guid(i)
        book.characters[guid] = {
            guid = guid, names = { { first = "Maruë", surname = "Vale", from = now } },
            firstSeen = now, lastSeen = now + i, level = 20, seen = { mapID = 12, x = i / 1000, time = now },
        }
        book.sightings[guid] = { { me = SELF.guid, time = now, last = now + i, x = i / 1000, y = 0.75,
            level = 20, mapID = 12, subZone = "Traveler’s Rest", src = "plate" } }
    end
    book.characters[Guid(1)].extra = { [1] = 0.001, [4] = {}, ["1"] = "line\n\000tail", unknown = false }
    return book
end

local function Open(account, perCharacter, api, beforeLoad)
    mock.Reset()
    AdventurersDiaryDB, AdventurersDiaryCharDB, C_EncodingUtil = account, perCharacter, api
    Enum = Copy(Enum)
    Enum.CompressionMethod, Enum.CompressionLevel = { Zlib = 1 }, { OptimizeForSpeed = 1 }
    local ns = T.Load()
    mock.SetUnit("player", SELF)
    local messages = {}
    DEFAULT_CHAT_FRAME.AddMessage = function(_, message) messages[#messages + 1] = message end
    if beforeLoad then beforeLoad(ns) end
    mock.fire("ADDON_LOADED", ns.addonName)
    return ns, messages
end

Section("a schema 8 diary keeps authoritative tables until a saved trial is verified")
local api = Codec()
local oldBook = Book(260)
local own, shared = { data = Copy(oldBook) }, { settings = { shareDiary = false }, shared = Book(2) }
local inactive = Copy(shared.shared)
local ns = Open(shared, own, api)
Eq(ns.db.schema, 19, "the previous schema migrates on load")
Check(Same(ns.db.characters, oldBook.characters) and Same(ns.db.sightings, oldBook.sightings),
    "migration keeps old records unchanged")

ns.On("PLAYER_LOGOUT", function()
    ns.db.characters[Guid(1)].extra["1"] = "last change\000é"
    ns.db.sightings[Guid(1)][2] = { me = SELF.guid, time = 1763850999, hostile = true }
end)
ns.ShareDiary(true)
mock.fire("PLAYER_LOGOUT")
local stagedOwn, savedShared = Copy(own), Copy(shared)
local trial = stagedOwn.data.peopleStorageTrial
Check(trial and trial.characters and trial.sightings, "both large sections were staged")
Check(#trial.characters.blocks > 1 and #trial.sightings.blocks > 1, "a large store spans multiple independent blocks")
Eq(stagedOwn.data.peopleStorage, nil, "the first save uses no compressed-only sections")
Check(Same(savedShared.shared, inactive), "the pending share change did not touch the inactive diary")
Check(Same(stagedOwn.data.graph.entities.characters, ns.db.characters)
    and Same(stagedOwn.data.graph.relationships.sightings, ns.db.sightings),
    "both plain sections keep changes made during logout")
mock.fire("PLAYER_LOGOUT")
Eq(own.data.peopleStorage, nil, "another save in the same session cannot promote its trial")

shared, own = Copy(savedShared), Copy(stagedOwn)
ns = Open(shared, own, api)
Check(ns.diaryShared and Same(ns.db.characters, inactive.characters), "the new selection opens the shared book")
Check(Same(own, stagedOwn), "the inactive trial stays intact")
ns.ShareDiary(false)
mock.fire("PLAYER_LOGOUT")
Check(shared.shared.peopleStorageTrial ~= nil and shared.shared.peopleStorage == nil,
    "the shared book stages its trial independently")
local stagedShared = Copy(shared)
ns = Open(shared, own, api)
Check(not ns.dbReadOnly and not ns.diaryShared, "the migrated per-character book opens after switching back")
Check(Same(ns.db.characters, stagedOwn.data.graph.entities.characters)
    and Same(ns.db.sightings, stagedOwn.data.graph.relationships.sightings),
    "a fresh load keeps the authoritative data")
Check(Same(shared.shared, stagedShared.shared), "opening the own book did not read the shared trial")
ns.db.characters[Guid(1)].extra["1"] = "edit after verification"
ns.db.sightings[Guid(1)][2].level = 23
local liveCharacters, liveSightings = Copy(ns.db.characters), Copy(ns.db.sightings)
mock.fire("PLAYER_LOGOUT")
local savedOwn = Copy(own)
Check(savedOwn.data.peopleStorage and savedOwn.data.peopleStorage.characters and savedOwn.data.peopleStorage.sightings,
    "a verified fresh load permits the next save to use only compressed sections")
Eq(savedOwn.data.peopleStorageTrial, nil, "promoting the trial removes the redundant copy")
Eq(savedOwn.data.graph.entities.characters, nil, "the plain characters were omitted from the snapshot")
Eq(savedOwn.data.graph.relationships.sightings, nil, "the plain sightings were omitted from the snapshot")
Eq(savedOwn.data.format, "unrelated field", "other stored fields survive packing")
Check(Same(savedOwn.data.graph.annotations.notes, oldBook.notes), "authored notes survive packing")
ns = Open(shared, own, api)
Check(Same(ns.db.characters, liveCharacters) and Same(ns.db.sightings, liveSightings),
    "every value survives a compressed-only reload, including edits after trial verification")
Eq(ns.Sightings.For(Guid(1))[2].hostile, true, "normal sighting reads work after restoration")

local sharedOnly, ownInactive = Copy(stagedShared), Copy(savedOwn)
sharedOnly.settings.shareDiary = true
local sharedReader = Open(sharedOnly, ownInactive, api)
Check(sharedReader.diaryShared and not sharedReader.dbReadOnly, "the shared trial opens")
mock.fire("PLAYER_LOGOUT")
Check(sharedOnly.shared.peopleStorage and not sharedOnly.shared.peopleStorageTrial,
    "the shared trial promotes when that diary is next loaded and saved")
Check(Same(ownInactive, savedOwn), "promoting the shared trial leaves the other diary alone")

Section("a compressed schema 16 diary migrates and saves as a graph")
local legacyPacked = Copy(savedOwn)
LegacyLayout(legacyPacked.data, 16)
Check(legacyPacked.data.peopleStorage.characters and legacyPacked.data.peopleStorage.sightings
    and legacyPacked.data.characters == nil and legacyPacked.data.sightings == nil,
    "the legacy fixture has compressed sections and no plain copy")
ns = Open({}, legacyPacked, api)
Check(not ns.dbReadOnly and ns.db.schema == 19, "the compressed diary opens at the new schema")
Check(Same(ns.db.characters, liveCharacters) and Same(ns.db.sightings, liveSightings),
    "legacy compressed entities and sighting relationships survive migration")
mock.fire("PLAYER_LOGOUT")
Check(legacyPacked.data.graph and legacyPacked.data.characters == nil and legacyPacked.data.sightings == nil
    and legacyPacked.data.notes == nil, "the saved graph supersedes flat stores")
ns = Open({}, legacyPacked, api)
Check(not ns.dbReadOnly and Same(ns.db.characters, liveCharacters) and Same(ns.db.sightings, liveSightings)
    and Same(ns.db.notes, oldBook.notes), "migrated records and authored notes survive a save and reload")

Section("erase and wipe do not resurrect packed data")
ns = Open(shared, Copy(savedOwn), api)
own = AdventurersDiaryCharDB
ns.Characters.Forget(Guid(1))
mock.fire("PLAYER_LOGOUT")
ns = Open(shared, own, api)
Eq(ns.db.characters[Guid(1)], nil, "a forgotten character stays erased")
Eq(ns.db.sightings[Guid(1)], nil, "their sightings stay erased")
ns.WipeData()
mock.fire("PLAYER_LOGOUT")
ns = Open(shared, own, api)
Check(not ns.dbReadOnly and next(ns.db.characters) == nil and next(ns.db.sightings) == nil,
    "an empty diary reopens after a wipe")
Eq(own.data.peopleStorage, nil, "an empty diary saved no old blocks")
Check(Same(shared.shared, stagedShared.shared), "erasing one diary did not change the other")

Section("an unusable or stale trial leaves the plain diary writable")
local function TrialFailure(label, change, decoder)
    local character = Copy(stagedOwn)
    if change then change(character.data) end
    local expectedCharacters = Copy(character.data.graph.entities.characters)
    local expectedSightings = Copy(character.data.graph.relationships.sightings)
    local ns = Open({}, character, decoder)
    Check(not ns.dbReadOnly, label .. " does not block capture")
    Check(Same(ns.db.characters, expectedCharacters) and Same(ns.db.sightings, expectedSightings),
        label .. " cannot overwrite the authoritative tables")
    mock.fire("PLAYER_LOGOUT")
    Check(character.data.peopleStorage == nil and character.data.peopleStorageTrial == nil,
        label .. " keeps the next save plain")
    ns = Open({}, character, api)
    mock.fire("PLAYER_LOGOUT")
    Check(character.data.peopleStorageTrial and not character.data.peopleStorage,
        label .. " can stage a fresh trial on a later load")
end

TrialFailure("missing codec", nil, nil)
TrialFailure("corrupt trial", function(book) book.peopleStorageTrial.sightings.blocks[1] = "1032:AAAA" end, api)
TrialFailure("stale trial", function(book)
    book.graph.entities.characters[Guid(1)].extra["1"] = "newer plain value"
    book.graph.relationships.sightings[Guid(2)] = nil
end, api)

local lostTrial = Copy(stagedOwn)
lostTrial.data.peopleStorageTrial = nil
ns = Open({}, lostTrial, api)
mock.fire("PLAYER_LOGOUT")
Check(lostTrial.data.peopleStorageTrial and not lostTrial.data.peopleStorage
    and Same(lostTrial.data.graph.entities.characters, stagedOwn.data.graph.entities.characters)
    and Same(lostTrial.data.graph.relationships.sightings, stagedOwn.data.graph.relationships.sightings),
    "a missing trial leaves the plain book intact")

Section("write errors and silent conversions leave authoritative plain data")
local function WriteFailure(api)
    local original, character = Book(260), {}
    character.data = Copy(original)
    local ns = Open({}, character, api)
    mock.fire("PLAYER_LOGOUT")
    Check(character.data.peopleStorage == nil and character.data.peopleStorageTrial == nil,
        "a failed write did not publish an incomplete format")
    Check(Same(character.data.graph.entities.characters, original.characters)
        and Same(character.data.graph.relationships.sightings, original.sightings),
        "the uncompressed records stay complete")
    Check(not ns.dbReadOnly, "ordinary capture remains enabled")
end

WriteFailure(nil)
local throwing = Codec()
throwing.CompressString = function() error("codec unavailable") end
WriteFailure(throwing)
local missing = Codec()
missing.SerializeCBOR = function() return nil end
WriteFailure(missing)
local lossy = Codec()
local deserialize = lossy.DeserializeCBOR
lossy.DeserializeCBOR = function(bytes)
    local rows = deserialize(bytes)
    for _, record in pairs(rows) do
        if record.names then record.names[1].first = "truncated" else record[1].src = nil end
    end
    return rows
end
WriteFailure(lossy)

local larger = Codec()
local encode, decode = larger.EncodeBase64, larger.DecodeBase64
larger.EncodeBase64 = function(token) return encode(token) .. string.rep("A", 2048) end
larger.DecodeBase64 = function(text) return decode(text:sub(1, 8)) end
WriteFailure(larger)

local mixed = Codec()
local compress = mixed.CompressString
local calls = 0
mixed.CompressString = function(...)
    calls = calls + 1
    if calls == 2 then return nil end
    return compress(...)
end
local mixedOwn = { data = Book(260) }
local mixedOriginal = Copy(mixedOwn.data)
ns = Open({}, mixedOwn, mixed)
mock.fire("PLAYER_LOGOUT")
Check(mixedOwn.data.peopleStorageTrial and mixedOwn.data.peopleStorageTrial.sightings
    and not mixedOwn.data.peopleStorageTrial.characters,
    "failure in a later block leaves the whole affected section in plaintext")
Check(Same(mixedOwn.data.graph.entities.characters, mixedOriginal.characters),
    "the first successful block did not remove its plain rows")
ns = Open({}, mixedOwn, mixed)
Check(Same(ns.db.characters, mixedOriginal.characters) and Same(ns.db.sightings, mixedOriginal.sightings),
    "mixed plaintext and compressed sections reopen together")
mock.fire("PLAYER_LOGOUT")
Check(mixedOwn.data.peopleStorage and mixedOwn.data.peopleStorage.sightings
    and mixedOwn.data.graph.relationships.sightings == nil and mixedOwn.data.peopleStorageTrial
    and mixedOwn.data.peopleStorageTrial.characters and mixedOwn.data.graph.entities.characters,
    "only a section that already survived a read can be saved without its plain copy")
local mixedWithBadTrial = Copy(mixedOwn)
mixedWithBadTrial.data.peopleStorageTrial.characters.blocks[1] = "1032:AAAA"
ns = Open({}, mixedWithBadTrial, mixed)
Check(not ns.dbReadOnly and Same(ns.db.characters, mixedOriginal.characters)
    and Same(ns.db.sightings, mixedOriginal.sightings), "a bad trial leaves an already packed companion section readable")
mock.fire("PLAYER_LOGOUT")
Check(mixedWithBadTrial.data.peopleStorage and mixedWithBadTrial.data.peopleStorage.sightings
    and mixedWithBadTrial.data.peopleStorageTrial == nil
    and Same(mixedWithBadTrial.data.graph.entities.characters, mixedOriginal.characters),
    "the failed section stays plain and the verified section stays compressed")
ns = Open({}, mixedOwn, mixed)
mock.fire("PLAYER_LOGOUT")
Check(mixedOwn.data.peopleStorage.characters and mixedOwn.data.peopleStorage.sightings
    and mixedOwn.data.peopleStorageTrial == nil, "a later verified section also promotes")

local oversizedOwn = { data = Book(260) }
oversizedOwn.data.sightings[Guid(1)][1].extra = string.rep("a", 70 * 1024)
local oversized = Copy(oversizedOwn.data.sightings)
ns = Open({}, oversizedOwn, Codec())
mock.fire("PLAYER_LOGOUT")
Check(oversizedOwn.data.peopleStorageTrial and oversizedOwn.data.peopleStorageTrial.characters
    and Same(oversizedOwn.data.graph.relationships.sightings, oversized),
    "an oversized record falls back to plain without losing bytes")

Section("unreadable saves remain intact and can be retried")
local function ReadFailure(case, mutate, decoder)
    local account, character = Copy(savedShared), Copy(savedOwn)
    account.settings.shareDiary = false
    if mutate then mutate(character.data) end
    local beforeAccount, beforeCharacter = Copy(account), Copy(character)
    local ns, messages = Open(account, character, decoder)
    Check(ns.dbReadOnly and ns.dbPackedReadFailed, case .. " is a storage read error")
    Check(table.concat(messages, " "):find("Recording is paused", 1, true), case .. " gave a recovery message")
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_LOGOUT")
    ns.WipeData()
    Check(AdventurersDiaryDB == account and AdventurersDiaryCharDB == character and Same(account, beforeAccount)
        and Same(character, beforeCharacter), case .. " preserved both files after attempted writes")
    return account, character
end

local blockedAccount, blockedCharacter = ReadFailure("missing codec")
ns = Open(blockedAccount, blockedCharacter, api)
Check(Same(ns.db.characters, liveCharacters) and Same(ns.db.sightings, liveSightings),
    "restoring codec availability reopens the exact saved records")
ReadFailure("unknown format", function(book) book.peopleStorage.format = 2 end, api)
ReadFailure("missing envelope", function(book) book.peopleStorage = nil end, api)
ReadFailure("missing section", function(book) book.peopleStorage.sightings = nil end, api)
ReadFailure("missing block", function(book) table.remove(book.peopleStorage.sightings.blocks, 2) end, api)
ReadFailure("duplicate block", function(book)
    local blocks = book.peopleStorage.characters.blocks
    blocks[2] = blocks[1]
end, api)
ReadFailure("invalid payload", function(book) book.peopleStorage.sightings.blocks[2] = "1032:AAAA" end, api)
ReadFailure("conflicting plain data", function(book) book.graph.entities.characters = {} end, api)
local brokenReader = Copy(api)
brokenReader.DecompressString = function() error("zlib decode failed") end
ReadFailure("decompression error", nil, brokenReader)

local readOnlyCodec = Copy(api)
readOnlyCodec.CompressString = nil
local restoredOwn = Copy(savedOwn)
ns = Open({ settings = { shareDiary = false } }, restoredOwn, readOnlyCodec)
mock.fire("PLAYER_LOGOUT")
Check(Same(restoredOwn.data.graph.entities.characters, liveCharacters)
    and Same(restoredOwn.data.graph.relationships.sightings, liveSightings)
    and restoredOwn.data.peopleStorage == nil, "a client that can only decode keeps the full tables on its next write")

Section("a failure after unpacking leaves the original diary retryable")
local earlyOwn = Copy(savedOwn)
local earlyBook = earlyOwn.data
LegacyLayout(earlyBook, 10)
local anchor = "e:23"
local exactText = "I kept the original words.\nSecond line: déjà vu."
earlyBook.journalOutings = { [SELF.guid] = { ["2026-11-19"] = { [123] = { entryRef = anchor, note = exactText } } } }
earlyBook.storyChoices = { [SELF.guid] = { [anchor] = { hidden = { fight = true } } } }
earlyBook.publishedBook = { startedAt = 200, owners = { [SELF.guid] = { editions = {
    [anchor] = { title = "Older words", through = 302, parts = {
        { from = 200, to = 302, blocks = {
            { key = "scene", at = 201, text = exactText, support = {}, people = {}, stories = {} },
        } },
    } },
} } } }
local inactiveAccount = { schema = 2, settings = { shareDiary = false }, shared = Copy(stagedShared.shared) }
local inactiveBook = inactiveAccount.shared
local untouchedAccount, untouchedCharacter = Copy(inactiveAccount), Copy(earlyOwn)
local failed, messages = Open(inactiveAccount, earlyOwn, api, function(addon)
    addon._test.DiarySteps[12] = function(candidate)
        candidate.journalOutings[SELF.guid]["2026-11-19"][123].note = "partial migration"
        candidate.storyChoices[SELF.guid][anchor] = nil
        candidate.characters[Guid(1)] = nil
        error("late migration failure")
    end
end)
Check(failed.dbReadOnly and failed.dbMigrationFailed and not failed.dbPackedReadFailed,
    "a late migration failure blocks writes after a successful codec restore")
Check(table.concat(messages, " "):find("Recording is paused", 1, true), "the failure uses the existing recovery notice")
mock.fire("PLAYER_LOGIN")
mock.fire("PLAYER_LOGOUT")
failed.WipeData()
Check(AdventurersDiaryDB == inactiveAccount and AdventurersDiaryCharDB == earlyOwn and earlyOwn.data == earlyBook
    and inactiveAccount.shared == inactiveBook and Same(inactiveAccount, untouchedAccount)
    and Same(earlyOwn, untouchedCharacter), "a late error preserves packed bytes, user choices, notes and both envelopes")

local retried = Open(inactiveAccount, earlyOwn, api)
Check(not retried.dbReadOnly and retried.db.schema == 19, "a fresh load can commit after the fault is gone")
Eq(retried.db.historyFormat, "social-diary.forever-history.v1", "the schema identifies its own history format")
Check(Same(retried.db.characters, liveCharacters) and Same(retried.db.sightings, liveSightings)
    and inactiveAccount.shared == inactiveBook, "retry recovers the exact decoded data and leaves the other book alone")
Check(Same(retried.db.journalOutings, earlyBook.journalOutings) and Same(retried.db.storyChoices, earlyBook.storyChoices),
    "retry keeps literal authored words, anchors and choices")
Eq(retried.PublishedBook.Get(SELF.guid, anchor).parts[1].blocks[1].text, exactText,
    "an already stored manuscript remains literal")
mock.fire("PLAYER_LOGOUT")
retried = Open(inactiveAccount, earlyOwn, api)
Check(not retried.dbReadOnly and Same(retried.db.journalOutings, earlyBook.journalOutings)
    and Same(retried.db.storyChoices, earlyBook.storyChoices), "the new layout and user material reopen after a mock save")
Eq(retried.PublishedBook.Get(SELF.guid, anchor).parts[1].blocks[1].text, exactText, "the manuscript survives the saved round trip")

local tagged = Copy(earlyOwn)
LegacyLayout(tagged.data, 12)
local fromTagged = Open(Copy(inactiveAccount), tagged, api)
Check(not fromTagged.dbReadOnly and fromTagged.db.schema == 19, "the exact previous history lineage upgrades")
Eq(fromTagged.PublishedBook.Get(SELF.guid, anchor).parts[1].blocks[1].text, exactText,
    "upgrading the tagged book preserves its published dating and words")

local previous = Copy(earlyOwn)
LegacyLayout(previous.data, 13)
local converted = Open(Copy(inactiveAccount), previous, api)
Check(not converted.dbReadOnly and converted.db.schema == 19, "schema 13 installs an empty revision store")
Eq(next(converted.db.historyRevisions), nil, "migration does not manufacture a pre-upgrade checkpoint")
Eq(converted.PublishedBook.Get(SELF.guid, anchor).parts[1].blocks[1].text, exactText,
    "an existing literal paragraph does not gain inferred claims during migration")

local schema14 = Copy(previous)
LegacyLayout(schema14.data, 14)
local preserved = Copy(schema14.data.publishedBook)
local upgraded = Open(Copy(inactiveAccount), schema14, api)
Check(not upgraded.dbReadOnly and upgraded.db.schema == 19, "a valid schema 14 diary accepts the new claim selectors")
Check(Same(upgraded.db.publishedBook, preserved), "the capability migration preserves the previous editions and undo")

Section("combined rewrite needs a reader that can undo every perspective")
local schema15 = Copy(schema14)
LegacyLayout(schema15.data, 15)
local home15 = schema15.data.publishedBook.owners[SELF.guid]
local originalEdition = home15.editions[anchor]
home15.subjects = { memoir = Copy(originalEdition) }
home15.rewriteUndo = { scopes = { [anchor] = { through = originalEdition.through, edition = Copy(originalEdition) } } }
local previousBook = Copy(schema15.data.publishedBook)
local inactiveShared = Copy(inactiveAccount)
local sharedBefore = Copy(inactiveShared.shared)
local beforeCombinedUndo = Open(inactiveShared, schema15, api)
Check(not beforeCombinedUndo.dbReadOnly and beforeCombinedUndo.db.schema == 19,
    "the diary uses a new schema before the old writer could apply dated-only undo to a combined rewrite")
Check(Same(beforeCombinedUndo.db.publishedBook, previousBook), "the migration preserves dated and subject words and dated undo")
mock.fire("PLAYER_LOGOUT")
local reopenedCombinedUndo = Open(inactiveShared, schema15, api)
Check(Same(reopenedCombinedUndo.db.publishedBook, previousBook) and Same(inactiveShared.shared, sharedBefore),
    "the upgraded private book reopens and preserves the inactive shared book")

local broken = Copy(previous)
LegacyLayout(broken.data, 14)
broken.data.historyRevisions = { format = "broken" }
local brokenBefore = Copy(broken)
local failedRevision = Open(Copy(inactiveAccount), broken, api)
Check(failedRevision.dbReadOnly and failedRevision.dbMigrationFailed, "a malformed revision store blocks the staged load")
failedRevision.SaveDB()
Check(Same(broken, brokenBefore), "the failed revision load preserves the original save")

local missing = Copy(previous)
LegacyLayout(missing.data, 14)
missing.data.historyRevisions = nil
local missingBefore = Copy(missing)
local failedMissing = Open(Copy(inactiveAccount), missing, api)
Check(failedMissing.dbReadOnly and failedMissing.dbMigrationFailed, "a missing current revision store is not repaired as empty")
failedMissing.SaveDB()
Check(Same(missing, missingBefore), "the missing store rejection preserves the original save")
