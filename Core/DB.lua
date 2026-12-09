-- SavedVariables bootstrap.
--
-- DAT-1: each character keeps a diary of its own, unless the user shares one
-- between all of them (the Memory settings). Two files hold it:
--
--   AdventurersDiaryDB      account-wide: the account settings, the user's own
--                      characters, and the shared diary once there is one.
--   AdventurersDiaryCharDB  per character: that character's settings, and its own
--                      diary while the diary is not shared.
--
-- The settings themselves are per character, all but ACCOUNT_SETTINGS below.
-- .claude/rules/settings.md says how to choose for a new one.
--
-- Capture and history use ns.history, the graph for the selected book.
-- ns.db provides that book's settings, publication and bookkeeping.
-- Historical revision payloads can load later through the archive addon.

local addonName, ns = ...

-- Three version numbers, each saved as `schema` in what it numbers: a diary
-- (the shared one, or a character's own), the account file around it, and
-- the per-character file. They move apart: a file can be converted at one
-- login while a diary that is not loaded waits for its next. Bump one with a
-- step in its list below.
local Store = ns.HistoryStore
local Legacy = ns.LegacyDiary
local CopySaved = Legacy.CopySaved
local PEOPLE_STORAGE_SCHEMA = 9
local GRAPH_SCHEMA = 17
local ARCHIVE_SCHEMA = 18
local KIT_SCHEMA = 19
local SCHEMA_VERSION = 20 -- a diary
local HISTORY_SCHEMA = 12 -- first diary with an explicit lineage marker
local REVISION_SCHEMA = 14 -- first diary with a required revision store
local HISTORY_FORMAT = "social-diary.forever-history.v1"  -- Existing saves use this format marker.
local ACCOUNT_SCHEMA = 4     -- AdventurersDiaryDB, apart from the shared diary
local CHARACTER_SCHEMA = 3   -- AdventurersDiaryCharDB, apart from its own diary

-- One diary: everything recorded about other players, and the roads of the
-- characters who write into it. Each record notes which of the user's
-- characters was there (`me`, `addedBy`, or keyed by their GUID), so a shared
-- diary can still tell them apart.
local DIARY = {
    schema = SCHEMA_VERSION,
    historyFormat = HISTORY_FORMAT,

    storyChoices = {},    -- Player decisions about generated stories, by owner and outing
    publishedBook = { owners = {} }, -- Settled dated prose and last rewrite, by owner
    memorable = {},
    journeyRaw = {},    -- JRN-18: raw breadcrumbs, a ring buffer, only with debug on

    -- Bookkeeping that is about the addon rather than about other players.
    meta = {
        lastLogin = nil,
        -- [guid] = when that character began this diary: { time, zone,
        -- level }. Stamped still (ns.TouchOwnCharacter), though the
        -- bookplate that showed it went with the front matter (2 Nov 2026).
        begun = {},

        nextSessionId = 1,
        openSession = nil,  -- id of the one open together session (SES-1)
        nextVisitId = 1,    -- Core/Instances.lua's ids (INS-1)
        openVisit = nil,    -- id of the one open visit (Core/Instances.lua)
        nextMatchId = 1,    -- Core/Matches.lua's ids
        openMatch = nil,    -- id of the one open match (Core/Matches.lua)
        -- The last roll-up warning given (Matches.WarningDue): 25, 10, 5..1
        -- matches before the oldest board fades. Cleared when there is room.
        matchWarned = nil,
        nextNoteId = 1,     -- Core/Notes.lua's ids (DIA-11)
        nextJourneyID = 1,  -- immutable route, sitting and entry serials
        journeyGeneration = 0, -- invalidates refs to domain IDs that reset on a full wipe

        -- The group as last seen, so a /reload does not read every member as
        -- having just joined (SES-3). `time` keeps it honest across a logout.
        roster = { members = {} },

        -- [guid] = when they last got a reunion toast, for the cooldown. Saved
        -- so a /reload does not reset it.
        greeted = {},
        -- [guid] = the last nearby pulse in an observed encounter.
        nearbySeen = {},

        -- [guid] = true: taken out of the diary, so auto-add never puts them
        -- back (Core/AutoAdd.lua). A new table, filled empty on an older
        -- diary by the defaults; nothing to convert.
        declined = {},
    },
}

-- The settings that belong to the person at the keyboard rather than to one
-- character. Every key not listed here is per character.
local ACCOUNT_SETTINGS = {
    -- DAT-1: one diary for every character instead of one each. Read at
    -- login only: a change applies after a /reload (ns.ShareDiary).
    shareDiary = false,
    -- Stored, no longer read (2 Nov 2026, STEPS.account[2]): PRV-4's front
    -- matter read, and the old introduction turned through to its end or
    -- its label dismissed. Both went with the front matter; kept so no
    -- saved field is dropped.
    frontRead = false,
    introDone = false,
    -- PRV-4: the introduction's tour on the loose sheet has been seen,
    -- finished or put away (UI/Windows/Intro/Tour.lua). Until then it is
    -- offered: the parcel at login (UI/Windows/Intro/Parcel.lua), and the
    -- book opened on nobody.
    -- Replaces frontRead and introDone, which stay stored but unread
    -- (STEPS.account[2]).
    introSeen = false,
    -- The note on the dungeon map has been shown: only ever the once
    -- (UI/Dungeon/Tutorial.lua).
    dungeonTutorialSeen = false,
    -- HNT-10: the hints on the pages (Core/Hints.lua). About the person, as
    -- the hints' own record is.
    showHints = true,
    -- The roll-up warnings (25, 10, 5..1 matches before the oldest
    -- battleground board fades): a notice, switched off here
    -- (Core/Matches.lua's WarningDue, the hint in UI/Journal/Hints.lua).
    boardWarnings = true,
    -- A notice on the page the first time the journal opens after a major
    -- update (2.x to 3.0), linking the Changelog (Core/Hints.lua's
    -- Installed). Its own switch, beside Show hints.
    showUpdateHint = true,
    -- A notice the first time the diary is read in a translation (each
    -- language once, Core/Hints.lua's Languages): it is machine-made, and
    -- how to suggest a better wording. Its own switch, beside the update's.
    showLanguageHint = true,
    -- The "Suggest Translation" slip behind the book's top edge, where the
    -- diary reads a translation (UI/Windows/Suggest/Strip.lua): out or
    -- put away, Settings > Language. The account's, as the language is.
    -- An added field: an older table gets it from here, no step.
    showSuggestStrip = true,
    -- "Diary Size" (Settings > Interface): the diary's windows, in percent
    -- of their designed size, 100 to 200, held to what fits the screen
    -- (UI/Kit/Scale.lua). The account's: a screen is the person's, not the
    -- character's.
    diaryScale = 100,
    largeStoryText = false,
    outingTerrain = false,  -- minimap close-ups on explored parts of outings
    -- The diary's language: "auto" (the client's) or a locale's id
    -- ("deDE"). Read as the files load, before InitDB, straight from the
    -- saved table (Locales/Locale.lua); a change applies after a reload.
    language = "auto",
    shareWithParty = false,
    shareWithFriends = true,
    shareWithTradePartners = false,
    shareTradeItemHistoryOnward = false,
    debug = false,
}

-- AdventurersDiaryDB.hints: when the hints on the pages may come and which have
-- (Core/Hints.lua's header says each field). Account-wide, beside the
-- settings rather than among them: a record, not a choice (HNT-9).
local HINTS = {
    seen = {},
    retired = {},
    again = {},
    played = 0,
    sittingShown = 0,
    opens = 0,
    remembers = 0,
    -- [locale id] = when the translation's notice was shown in it. New in
    -- 4.0 as a plain table: no step fills it, an older record gets it empty.
    languages = {},
}

local CHARACTER_SETTINGS = {
    storeChat = true,   -- INT-3: chat storage can be switched off
    chatLines = 50,     -- INT-3: lines of chat kept per character...
    chatUnlimited = false,  -- ...or every line
    -- INT-2 and SIG-7 in one: interactions with people outside the diary
    -- are deleted after this, and raw sightings of anyone roll up into
    -- per-person summaries. One window, so the Recently nearby page never
    -- lists a day whose "dealt with" marks are already gone. Decision D3.
    bufferDays = 30,
    -- Battlegrounds: the full board (every player, every number) is kept
    -- for this many of the newest matches; older ones roll up to their
    -- header and the diary's people (Core/Matches.lua, Jan 9 Nov 2026).
    battlegroundBoards = 100,
    toasts = true,      -- REU-1
    nearbyToasts = true,  -- REU-5
    memorableEntries = true,
    memorableMotion = true,
    memorableSound = true,
    memorableReadTime = 7,
    toastCooldownMinutes = 10,  -- at most one toast per person this often
    foeToastsUncooled = false,  -- ...except for foes, if asked (world PvP)
    -- toastAt: where the toast lies, { x, y } of its top from the
    -- screen's top middle, once moved (UI/Windows/Reunion/Toast.lua). Unset is
    -- the default place.
    foeAlert = false,   -- a raid warning when a foe comes into view (Core/Reunions.lua)
    tooltips = true,    -- REU-4
    tooltipSeen = false,  -- REU-6: "Seen N times" for people outside the diary
    minimapButton = true,  -- the button on the minimap's edge (UI/Blizzard/Minimap.lua)
    minimapAngle = 225,  -- ...and where on the edge, in degrees from east: bottom left until dragged
    bookStack = true,   -- the journal's page stack grows with the diary and turns with the page
    flatSheets = false,  -- "Flat paper only": loose sheets (the map, notes) without folds, bends or grime; a person's name straight, no arc
    paperGrain = 100,   -- "Paper Texture Intensity", percent of the art grain's designed strength (Style.SetGrain)
    revealMap = false,  -- "Always show the whole map": the map sheets fill in unexplored areas too (UI/Map/Art.lua)
    dungeonRoute = true,  -- MAP-4: a run's map draws the usual way through (UI/Dungeon/Print.lua)
    openOnRun = true,   -- inside a dungeon or raid, opening the diary lays the run's map out (ns.UI.OpenJournal)
    -- The parcel at login has been torn open: from then on it comes back
    -- torn, the diary's note beside the book (UI/Windows/Intro/Parcel.lua).
    parcelOpened = false,
    detectSightings = true,  -- SIG-1: passive detection of nearby players
    autoAdd = false,    -- "Auto-Add Players": the one exception to DIA-1, off until the user asks (Core/AutoAdd.lua)
    autoAddGroupMinutes = 5,
    autoAddTradeCount = 0,
    autoAddSightings = true,
    keepRoute = true,   -- JRN-17: Your Diary keeps the character's own route
    useChronicle = true, -- Use compatible ForeverChronicle history in Your Diary
    peopleSort = "lastMet",  -- the People list's sort, a preference (People.SORTS)
    creatureSort = "lastEncounter",

    -- SIG-5: where passive detection pauses. Map ids (Classic's capital
    -- maps) and, as a fallback, zone names. A removed default is stored
    -- as false rather than nil, or the defaults would bring it back.
    cities = {
        [1453] = true,  -- Stormwind City
        [1454] = true,  -- Orgrimmar
        [1455] = true,  -- Ironforge
        [1456] = true,  -- Thunder Bluff
        [1457] = true,  -- Darnassus
        [1458] = true,  -- Undercity
        Dalaran = true, -- Forever's outdoor city on the Alterac Mountains map
    },
}

local function CopyTable(source)
    local copy = {}
    for key, value in next, source do copy[key] = value end
    return copy
end

local function ApplyDefaults(target, defaults, staged)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if type(target[key]) ~= "table" then
                assert(not staged or target[key] == nil, "invalid saved table")
                target[key] = {}
            elseif staged and next(value) then
                target[key] = CopyTable(target[key])
            end
            ApplyDefaults(target[key], value, staged)
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end

-- The migration steps, by the version each one reaches: STEPS.diary[5]
-- takes a diary from 4 to 5. A step gets the table as saved, before any
-- default is filled in, so a renamed key is still under its old name and the
-- new one is not yet there. Diary schema 4 and file schema 1 (11 Oct
-- 2026) began the per-character files without carrying older diaries
-- forward, as nobody but the developer had one; the steps start after.
local STEPS = { diary = {}, account = {}, character = {} }

-- 5 (28 Oct 2026): each character's route gains its sittings
-- (Core/Sittings.lua), filled once from the route's own gaps.
STEPS.diary[5] = function(t)
    if type(t.journey) ~= "table" then return end
    for _, j in pairs(t.journey) do
        if type(j) == "table" and j.sittings == nil then
            j.sittings = ns.Sittings.Lines(ns.Sittings.FromRoute(j))
            j.sittingsInferred = true
        end
    end
end

-- 6: automatic close calls stored a meter estimate in the same field as
-- player-entered health. Keep plausible estimates apart from that field
-- and remove copied close-call flags when the source estimate was invalid.
local function FixCloseCalls(j)
    local rejected, retained = {}, {}
    for _, call in ipairs(j.closeCalls or {}) do
        local fromMeter = type(call.took) == "number"
        if fromMeter then
            if call.took < 100 then call.estimatedPct = call.estimatedPct or call.pct end
            call.pct = nil
        end
        local t = call.t
        if type(t) == "number" then
            local invalid = fromMeter and call.took >= 100 and call.estimatedPct == nil
            local index = invalid and rejected or retained
            local starts = index[t] or {}
            index[t] = starts
            if type(call.seconds) == "number" then starts[t - call.seconds] = true end
        end
    end
    local function ClearLinkedEstimate(encounter)
        if not (encounter and encounter.closeCall) then return end
        local starts, supported = rejected[encounter.t], retained[encounter.t]
        if starts and starts[encounter.started] and not (supported and supported[encounter.started]) then
            encounter.closeCall = nil
        end
    end
    for _, gather in ipairs(j.gathering or {}) do
        ClearLinkedEstimate(gather.encounter)
        ClearLinkedEstimate(gather.recovery)
        if gather.closeCall and rejected[gather.fightAt] and not retained[gather.fightAt] then gather.closeCall = nil end
    end
end

STEPS.diary[6] = function(t)
    for _, j in pairs(type(t.journey) == "table" and t.journey or {}) do
        if type(j) == "table" then FixCloseCalls(j) end
    end
end

-- 7: gathering's copied close-call flags came from the meter. A
-- player-authored close call is linked at read time by its fight.
STEPS.diary[7] = function(t)
    for _, j in pairs(type(t.journey) == "table" and t.journey or {}) do
        if type(j) == "table" then
            for _, gather in ipairs(j.gathering or {}) do
                gather.closeCall = nil
                if gather.encounter then gather.encounter.closeCall = nil end
                if gather.recovery then gather.recovery.closeCall = nil end
            end
        end
    end
end

local function JourneyID(value)
    if type(value) == "number" and value > 0 and value < 9007199254740991 and value % 1 == 0 then return value end
end
ns.JourneyID = JourneyID

-- Route scopes share a diary-local serial so recreating an erased route
-- cannot give its old references a different meaning.
function ns.NewJourneyID()
    if ns.dbReadOnly or not ns.db then return end
    local meta = ns.db.meta
    local id = JourneyID(meta.nextJourneyID)
    if not id then return end
    meta.nextJourneyID = id + 1
    return id
end

function ns.JourneyReferenceGeneration()
    return ns.db.meta.journeyGeneration or 0
end

-- The old writing scope was a civil date and a timestamp. Attach it to
-- an entry only where both the annotation and the recorded start are
-- unambiguous. The old key and the user's actual writing stay saved.
local function BindOutingNotes(route, dates)
    if type(dates) ~= "table" then return end
    local sittings, memories = {}, {}
    for _, sitting in ipairs(ns.Sittings.List(route)) do
        if sitting.entryID then
            local from = sitting.from
            if sittings[from] == nil then sittings[from] = sitting.entryID else sittings[from] = false end
        end
    end
    for day, bucket in pairs(dates) do
        if type(day) == "string" and day:match("^%d%d%d%d%-%d%d%-%d%d$") and type(bucket) == "table" then
            for from, memory in pairs(bucket) do
                if JourneyID(from) and sittings[from] and type(memory) == "table"
                    and (type(memory.note) == "string" or type(memory.kept) == "table") then
                    if memories[from] == nil then memories[from] = memory else memories[from] = false end
                end
            end
        end
    end
    for from, memory in pairs(memories) do
        if memory and memory.entryRef == nil then memory.entryRef = ("e:%.0f"):format(sittings[from]) end
    end
end

-- Assign route and sitting identities in owner/list order. Reserve
-- ids already written by an interrupted migration before filling holes.
STEPS.diary[8] = function(t)
    if type(t.meta) ~= "table" then t.meta = {} end
    local owners = {}
    local routes = type(t.journey) == "table" and t.journey or {}
    for owner, route in pairs(routes) do
        if type(owner) == "string" and type(route) == "table" then owners[#owners + 1] = owner end
    end
    table.sort(owners)
    for _, owner in ipairs(owners) do ns.Sittings.PrepareIDs(routes[owner]) end

    local function Visit(rewrite)
        for _, owner in ipairs(owners) do
            local route = routes[owner]
            ns.Sittings.VisitIDs(route, rewrite)
            ns.Journey.VisitSourceIDs(route, rewrite)
        end
    end
    local serial = JourneyID(t.meta.nextJourneyID) or 1
    Visit(function(id)
        if JourneyID(id) and id >= serial then serial = id + 1 end
        return id
    end)
    local used = {}
    Visit(function(id)
        if JourneyID(id) and not used[id] then
            used[id] = true
            return id
        end
        local assigned = JourneyID(serial)
        if assigned then serial = serial + 1 end
        return assigned
    end)
    local notes = type(t.journalOutings) == "table" and t.journalOutings or {}
    for _, owner in ipairs(owners) do
        local route = routes[owner]
        route.sittingsInferred = nil
        BindOutingNotes(route, notes[owner])
    end
    t.meta.nextJourneyID = serial
    ns.Journey.Touch()
end

-- 9: characters and sightings can be saved in verified blocks. Older Lua
-- tables are already the live format. The new schema protects packed saves
-- from older readers even if they know the two store names.
STEPS.diary[PEOPLE_STORAGE_SCHEMA] = function() end

-- Start publication at installation of this schema. Existing facts and
-- authored words keep their current homes and their original readers.
STEPS.diary[11] = function(t)
    if t.publishedBook == nil then t.publishedBook = { owners = {}, startedAt = ns.Now() } end
end

-- Domain records and authored material keep their existing representation.
-- Older addon versions must not write over this history's newer semantics.
STEPS.diary[HISTORY_SCHEMA] = function(t)
    t.historyFormat = HISTORY_FORMAT
end

-- Subject manuscripts are optional. The previous writer cannot enforce
-- forgetting on them, so a downgrade must leave this diary read-only.
STEPS.diary[13] = function() end

-- No old assertion boundary can be reconstructed from a current record.
-- The first observed checkpoint establishes the new history's floor.
STEPS.diary[REVISION_SCHEMA] = function() end

-- Claim selectors can name fields on a projected fact as well as its
-- record. Older readers cannot validate the new selectors safely.
STEPS.diary[15] = function() end

-- A whole-book undo can cover dated and subject editions together. Older
-- readers could apply only the dated half of the transaction.
STEPS.diary[16] = function() end

-- Keep captured occurrences and relationships together with their revisions.
STEPS.diary[GRAPH_SCHEMA] = Store.Migrate

STEPS.diary[ARCHIVE_SCHEMA] = function(t)
    local graph = t.graph.revisions
    graph.historyRevisions = ns.HistoryRevisions.Prepare(graph.historyRevisions, true)
end

-- A kit is kept in its own annotation collection. Existing day and outing
-- notes keep their original dates, text and scope.
STEPS.diary[KIT_SCHEMA] = function(t)
    local annotations = t.graph.annotations
    annotations.kitKeepsakes = annotations.kitKeepsakes or {}
end

-- Feature-owned record layouts register their historical conversion before
-- the diary is opened. The version belongs to the diary, not the feature.
function ns.RegisterDiaryMigration(version, step)
    assert(version <= SCHEMA_VERSION and STEPS.diary[version] == nil)
    STEPS.diary[version] = step
end

-- Account 2 (2 Nov 2026): the tour replaces the front matter's introduction. A
-- reader who has read the front matter has seen what the tour shows, so it
-- is not offered to them again. frontRead and introDone stay as stored.
STEPS.account[2] = function(t)
    if type(t.settings) == "table" and t.settings.frontRead == true then
        t.settings.introSeen = true
    end
end

-- Account 3: extend the existing account-wide sharing switch to trading.
STEPS.account[3] = function(t)
    if type(t.settings) ~= "table" then return end
    local settings = t.settings
    if settings.shareWithPlayers == nil then
        settings.shareWithPlayers = settings.sharePartyQuestProgress
    end
    settings.sharePartyQuestProgress = nil
end

-- Account 4: a previously permitted trade exchange can carry forward to
-- other trade partners. Broader audiences also cover quest reports, so their
-- preferences start off and require an explicit choice.
STEPS.account[4] = function(t)
    if type(t.settings) ~= "table" then t.settings = {} end
    local settings = t.settings
    if settings.shareWithFriends == nil then settings.shareWithFriends = false end
    if settings.shareWithTradePartners == nil then
        local enabled = settings.shareWithPlayers == nil or settings.shareWithPlayers == true
        settings.shareWithTradePartners = enabled and settings.shareTradeItemStories == true
    end
    settings.shareWithPlayers = nil
    settings.sharePartyQuestHandIns = nil
    settings.shareTradeItemStories = nil
end

-- 2 (29 Oct 2026): the session gap is no longer a setting
-- (Core/Sessions.lua), so its saved value goes.
STEPS.character[2] = function(t)
    if type(t.settings) == "table" then t.settings.sessionGapMinutes = nil end
end

STEPS.character[3] = function(t)
    if type(t.settings) == "table" then t.settings.sharePartyQuestObjectives = nil end
end

-- Oldest first, bumping `schema` after each step, so a table that skipped
-- versions still walks every one. A table with no number is new, and so
-- current already.
local function Migrate(t, current, steps)
    t.schema = t.schema or current
    for version = t.schema + 1, current do
        if steps[version] then steps[version](t) end
        t.schema = version
    end
end

ns._test.Migrate = Migrate
ns._test.DiarySteps = STEPS.diary
ns._test.CharacterSteps = STEPS.character
ns._test.AccountSteps = STEPS.account

-- Before schema 4 the account file was the one diary, every character's.
-- It is kept as the shared diary rather than thrown away, so turning sharing
-- on finds it again; each character's own diary starts empty.
local function KeepOldDiary(account)
    if type(account.diary) ~= "table" or account.shared ~= nil then return end
    local old = {}
    for key, value in pairs(account) do
        old[key] = value
        account[key] = nil
    end
    account.own = old.meta and old.meta.characters
    if old.meta then old.meta.characters = nil end
    old.settings = nil
    account.shared = old
end

local function LegacyAccount(t)
    if t.shared ~= nil or type(t.diary) ~= "table" then return false end
    if t.schema == nil or t.schema == 1 or t.schema == 2 then return true end
    return t.schema == 3 and t.own == nil and type(t.characters) == "table" and type(t.meta) == "table"
end

local function UnsupportedSchema(t, current)
    if type(t) ~= "table" or t.schema == nil then return false end
    local version = t.schema
    return type(version) ~= "number" or version % 1 ~= 0 or version < 1 or version > current
end

local function UnsupportedDiary(source)
    if type(source) ~= "table" then return false end
    if UnsupportedSchema(source, SCHEMA_VERSION) then return true end
    if source.historyFormat ~= nil or (source.schema and source.schema >= HISTORY_SCHEMA) then
        return source.historyFormat ~= HISTORY_FORMAT or not source.schema or source.schema < HISTORY_SCHEMA
    end
    -- These structures identify the public branches whose same-numbered
    -- migrations mean something different from this Forever diary.
    return source.chosen ~= nil or source.strangers ~= nil or source.strangerMe ~= nil
end

local function StageProfile(source, bookKey)
    local stage, seen = {}, {}
    for key, value in next, source do
        if key ~= bookKey then stage[key] = CopySaved(value, seen) end
    end
    return stage
end

local function PrepareDiary(sourceAccount, sourceCharacter, selected, legacy, sharing)
    if selected and selected.schema and selected.schema >= REVISION_SCHEMA and selected.schema < GRAPH_SCHEMA then
        assert(type(selected.historyRevisions) == "table", "missing history revision store")
    end
    local stagedAccount = StageProfile(sourceAccount, "shared")
    local stagedCharacter = StageProfile(sourceCharacter, "data")
    -- A legacy step can write any part of the selected book. The current
    -- format only needs an isolated wrapper and the branches defaults touch.
    local migrating = selected and selected.schema and selected.schema < SCHEMA_VERSION
    local book = selected and (migrating and CopySaved(selected, {}) or CopyTable(selected)) or {}
    if book.schema and book.schema >= GRAPH_SCHEMA then
        Store.Stage(book)
    else
        assert(book.graph == nil, "legacy diary already contains a history graph")
    end
    if selected and not ns.PeopleStorage.Restore(book, selected.schema and selected.schema >= PEOPLE_STORAGE_SCHEMA) then
        return
    end
    if legacy then KeepOldDiary(stagedAccount) end
    Migrate(stagedAccount, ACCOUNT_SCHEMA, STEPS.account)
    Migrate(stagedCharacter, CHARACTER_SCHEMA, STEPS.character)
    ApplyDefaults(stagedAccount, { settings = ACCOUNT_SETTINGS, own = {}, hints = HINTS }, true)
    local settings = stagedCharacter.settings
    if type(settings) == "table" and settings.memorableEntries == nil
        and settings.toasts == false and settings.nearbyToasts == false then
        settings.memorableEntries = false
    end
    ApplyDefaults(stagedCharacter, {
        settings = CHARACTER_SETTINGS,
        dayReading = { chapters = {} },
        inventoryOrigins = {},
    }, true)
    if book.schema == nil then Store.Migrate(book) end
    Migrate(book, SCHEMA_VERSION, STEPS.diary)
    ApplyDefaults(book, DIARY, true)
    if not migrating then
        local graph = book.graph.revisions
        graph.historyRevisions = ns.HistoryRevisions.Prepare(graph.historyRevisions)
    end
    if type(book.publishedBook.startedAt) ~= "number" then book.publishedBook.startedAt = ns.Now() end
    if sharing then
        stagedAccount.shared, stagedCharacter.data = book, sourceCharacter.data
    else
        if not legacy then stagedAccount.shared = sourceAccount.shared end
        stagedCharacter.data = book
    end
    return stagedAccount, stagedCharacter, book
end

-- Publish only validated contents. Preserve the envelope table identities
-- and the unused diary so successful loads don't move the other profile.
local function CommitProfile(source, prepared)
    for key in next, source do
        if prepared[key] == nil then rawset(source, key, nil) end
    end
    for key, value in next, prepared do rawset(source, key, value) end
    return source
end

-- What is loaded this login: the diary in use and the two settings tables,
-- set by InitDB.
local account, character, diary

local function SettingsHome(key)
    return ACCOUNT_SETTINGS[key] ~= nil and account.settings or character.settings
end

-- Settings read and write whichever envelope owns each key. Only the
-- backing tables are saved, so these runtime views have no serialized aliases.
local function View()
    local settings = setmetatable({}, {
        __index = function(_, key) return SettingsHome(key)[key] end,
        __newindex = function(_, key, value) SettingsHome(key)[key] = value end,
    })
    return setmetatable({ settings = settings }, { __index = diary, __newindex = diary })
end

-- Whether the client handed back saved data this load.
--
-- Session 2 found a beta build that did not restore SavedVariables across
-- `/reload`: the file on disk was written correctly and came back empty on
-- the next load. Fixed in the client since, but the flag stays: it is cheap,
-- and the failure is invisible otherwise, since an empty database looks
-- exactly like a first run. Core/Events.lua reports it with debug on.
function ns.InitDB()
    local rawAccount, rawCharacter = AdventurersDiaryDB, AdventurersDiaryCharDB
    local needsProfile = Legacy.Vacant(rawAccount) or Legacy.Vacant(rawCharacter)
    local legacyLoaded
    if needsProfile or Legacy.Vacant(AdventurersDiaryCartographyDB) then
        legacyLoaded = Legacy.Load(Legacy.diary)
    end
    local importedAccount, importedCharacter
    if legacyLoaded then
        rawAccount, importedAccount = Legacy.Candidate(rawAccount, SocialDiaryDB)
        rawCharacter, importedCharacter = Legacy.Candidate(rawCharacter, SocialDiaryCharDB)
    end
    ns.dbMigrationBlocked = needsProfile and legacyLoaded == false
    ns.dbImportedLegacy = false
    local function Saved(t) return type(t) == "table" and next(t) ~= nil end
    local restored = Saved(rawAccount) or Saved(rawCharacter)
    local function InvalidTable(value) return value ~= nil and type(value) ~= "table" end
    local sourceAccount = type(rawAccount) == "table" and rawAccount or {}
    local sourceCharacter = type(rawCharacter) == "table" and rawCharacter or {}
    local legacy = LegacyAccount(sourceAccount)
    local sharing = not legacy and type(sourceAccount.settings) == "table" and sourceAccount.settings.shareDiary == true
    local selected = (sharing and sourceAccount or sourceCharacter)[sharing and "shared" or "data"]
    ns.dbPackedReadFailed = false
    ns.dbMigrationFailed = InvalidTable(rawAccount) or InvalidTable(rawCharacter) or InvalidTable(selected)
    ns.dbReadOnly = (not legacy and UnsupportedSchema(sourceAccount, ACCOUNT_SCHEMA))
        or UnsupportedSchema(sourceCharacter, CHARACTER_SCHEMA) or UnsupportedDiary(selected)
        or ns.dbMigrationFailed or ns.dbMigrationBlocked
    local stagedAccount, stagedCharacter, stagedDiary
    if not ns.dbReadOnly then
        local ok
        ok, stagedAccount, stagedCharacter, stagedDiary = pcall(PrepareDiary,
            sourceAccount, sourceCharacter, selected, legacy, sharing)
        ns.dbMigrationFailed = not ok
        ns.dbPackedReadFailed = ok and stagedAccount == nil
        ns.dbReadOnly = ns.dbMigrationFailed or ns.dbPackedReadFailed
    end

    -- A failed candidate leaves both SavedVariables globals and every nested
    -- source record untouched. The event dispatcher blocks capture and save.
    if ns.dbReadOnly then
        account, character, diary = PrepareDiary({}, {}, nil, false, false)
        ns.ownGUID = nil
    else
        account = CommitProfile(sourceAccount, stagedAccount)
        character = CommitProfile(sourceCharacter, stagedCharacter)
        diary = stagedDiary
        AdventurersDiaryDB, AdventurersDiaryCharDB = account, character
        if legacyLoaded then
            AdventurersDiaryCartographyDB = Legacy.Candidate(AdventurersDiaryCartographyDB, SocialDiaryCartographyDB)
            ns.dbImportedLegacy = importedAccount or importedCharacter
        end
    end
    -- Read once: the diary in use stays the same until the next load.
    ns.diaryShared = not ns.dbReadOnly and sharing
    ns.db = View()
    ns.history = Store.View(diary)
    ns.dbRestored = restored
    ns.Touch()
    return ns.db
end

function ns.DiaryUnavailable()
    if not ns.dbReadOnly then return false end
    if ns.dbMigrationBlocked then
        ns.Print(ns.L["recording is paused. Enable Social Diary Migration in the AddOns list and reload to bring over your diary."])
    elseif ns.dbPackedReadFailed or ns.dbMigrationFailed then
        ns.Print(ns.L["couldn’t open your saved diary. Recording is paused. Make a copy of your diary files before updating the addon or restoring a backup."])
    else
        ns.Print(ns.L["These pages need a newer version of Adventurers Diary. Update the addon to open them."])
    end
    return true
end

function ns.InventoryOriginsSaved()
    if character and not ns.dbReadOnly then return character.inventoryOrigins end
end

-- Acquired wording stays in the logged-in character's file, even when the
-- player uses a shared diary. Older character files initialize it on use.
function ns.ReadingSourcesSaved(create)
    if not character or ns.dbReadOnly then return end
    if not character.readingSources and create then character.readingSources = {} end
    if type(character.readingSources) == "table" then return character.readingSources end
end

-- Transient weather belongs to the player even when the diary is shared.
function ns.DiaryImmersion()
    if character and not ns.dbReadOnly then return character.immersion end
end

function ns.SaveDiaryImmersion(checkpoint)
    if character and not ns.dbReadOnly then character.immersion = checkpoint end
end

function ns.SaveDB()
    if not diary or ns.dbReadOnly then return end
    -- The setting may have changed to request a reload. Save the diary
    -- that was actually opened, and leave the other one's bytes alone.
    local home = ns.diaryShared and account or character
    local key = ns.diaryShared and "shared" or "data"
    ns.HistoryRevisions.SaveArchive()
    home[key] = ns.PeopleStorage.Snapshot(diary)
end

-- DAT-1: share one diary between all of the user's characters, or keep one
-- each. Takes effect at the next load, which the settings page does at once.
-- Nothing is copied either way: each diary is kept where it is, so switching
-- back finds it as it was.
function ns.ShareDiary(on)
    account.settings.shareDiary = on and true or false
end

-- The user's own characters, account-wide in either case, so that an alt is
-- never a stranger in another character's diary: [guid] = { first, surname,
-- realm, level, lastLogin }.
function ns.OwnCharacters()
    return account.own
end

-- Reading positions belong to this character even when the diary is shared.
function ns.DayReading()
    return character.dayReading
end

-- The hints' record (Core/Hints.lua), account-wide; nil before InitDB.
function ns.HintState()
    return account and account.hints
end

-- The user's settings, for the surfaces that read or set one by name (the
-- intro, the Recently nearby page, the toasts), so they do not reach into
-- the saved table's layout. SettingDefault is the shipped value, for a
-- reader that has to fall back on it.
function ns.Setting(key)
    return ns.db.settings[key]
end

-- SetSetting says so (SD_SETTING_CHANGED, Core/Events.lua), once the value
-- is written, so what a setting shows or hides follows it at once without
-- the settings page knowing who that is.
function ns.SetSetting(key, value)
    ns.db.settings[key] = value
    if ns.Fire then ns.Fire("SD_SETTING_CHANGED", key, value) end
end

function ns.SettingDefault(key)
    if ACCOUNT_SETTINGS[key] ~= nil then return ACCOUNT_SETTINGS[key] end
    return CHARACTER_SETTINGS[key]
end

-- Whether a setting is the account's rather than this character's.
function ns.IsAccountSetting(key)
    return ACCOUNT_SETTINGS[key] ~= nil
end

-- A setting that must be a positive number to mean anything (a window, a
-- gap), read with its default standing in for anything else: a hand-edited
-- SavedVariables file or an old build's value must not turn into "keep
-- nothing" or "never close".
function ns.PositiveSetting(key)
    local value = ns.db.settings[key]
    if type(value) ~= "number" or value <= 0 then return ns.SettingDefault(key) end
    return value
end

-- INT-2 and SIG-7's one window (D3), in days.
function ns.BufferDays()
    return ns.PositiveSetting("bufferDays")
end

-- The oldest time still inside the window: anything before it is pruned or
-- rolled up. `days` overrides the setting.
function ns.Cutoff(now, days)
    return (now or ns.Now()) - (days or ns.BufferDays()) * ns.DAY
end

-- PRV-3's "delete everything": the diary in use, this character's own or
-- the shared one. The settings stay, because they are the user's preferences
-- rather than data about anybody, and so does the list of the user's own
-- characters. The table is emptied in place rather than replaced, since it
-- is the object the client writes back at logout.
function ns.WipeData()
    if ns.dbReadOnly then return end
    local wipe = ns.RetryForget(true)
    if wipe ~= nil then return wipe end
    if ns.RetryForget() == false then return false, "pending" end
    ns.wipeGeneration = (ns.wipeGeneration or 0) + 1
    local serial, generation = diary.meta.nextJourneyID, ns.JourneyReferenceGeneration()
    for key in pairs(diary) do diary[key] = nil end
    ApplyDefaults(diary, DIARY)
    Store.Migrate(diary)
    diary.publishedBook.startedAt = ns.Now()
    diary.meta.nextJourneyID = serial
    -- Archive epochs are allocated below this serial before the wipe.
    diary.meta.archiveWipedBefore = serial
    diary.meta.journeyGeneration = generation + 1
    diary.meta.chronicleAfter = ns.Now()
    -- The saved tables are fresh already. This reaches what is kept in memory
    -- only: sighting encounters, the capture queue, waiting toasts, the
    -- picker's recent list.
    local complete = ns.ForgetEverywhere(nil)
    ns.TouchOwnCharacter()
    ns.Touch()
    return complete
end

-- DAT-3: a rough estimate before save compression. Count string bytes,
-- a flat rate for numbers and booleans, and the surrounding Lua syntax.
local function Size(value, depth)
    local kind = type(value)
    if kind == "string" then return #value + 4 end
    if kind ~= "table" or depth > 20 then return 8 end

    local total = 4
    for key, inner in pairs(value) do
        total = total + Size(key, depth + 1) + Size(inner, depth + 1) + 6
    end
    return total
end

-- The diary in use, not the account file around it: this character's whole
-- file while it keeps its own, the shared diary alone while it shares one.
function ns.EstimateSize()
    return Size(ns.diaryShared and diary or character, 0)
end

-- The same walk over one part of it: a character's route (Journey.Size).
function ns.EstimateSizeOf(value)
    return Size(value, 0)
end

-- Past this the Memory settings warn: the whole file is read at every login
-- and /reload (NFR-2), and diary history is never pruned.
ns.SIZE_WARNING = 20 * 1024 * 1024

-- A character whose bookplate stamp was taken this login before the client
-- knew the zone (TouchOwnCharacter).
local begunPending

-- The same login, once the client knows where it is: the zone the stamp
-- missed. On PLAYER_ENTERING_WORLD and ZONE_CHANGED_NEW_AREA (Core/Events.lua).
function ns.FillBegunZone()
    if not begunPending then return end
    local begun = ns.db.meta.begun[begunPending]
    local zone = ns.Where().zone
    if type(begun) ~= "table" then
        begunPending = nil
    elseif zone and zone ~= "" then
        begun.zone = begun.zone or zone
        begunPending = nil
    end
end

-- Records which of the user's own characters is logged in, so later records
-- can note who was present (DAT-1).
function ns.TouchOwnCharacter()
    local guid = ns.Plain(UnitGUID("player"))
    if not guid then return end

    -- Through the normalizer like every other name: build 70009 was seen to
    -- hand back the surname where UnitFullName used to put the realm, and the
    -- old code stored "Nye" as this character's realm.
    local first, surname = ns.NameFromUnit("player")
    local own = ns.OwnCharacters()
    local entry = own[guid] or {}

    entry.first = first or entry.first
    entry.surname = surname or entry.surname
    entry.realm = ns.Plain(GetRealmName())
    entry.level = ns.Plain(UnitLevel("player"), entry.level)
    entry.lastLogin = ns.Now()
    own[guid] = entry

    -- When this character began this diary: the first login it was seen at,
    -- and where, and at what level.
    local meta = ns.db.meta
    local begun = meta.begun[guid]
    if type(begun) ~= "table" then
        local where = ns.Where()
        begun = { time = entry.lastLogin, zone = where.zone, level = entry.level }
        meta.begun[guid] = begun
        -- At login the client may not know the zone yet (in the client,
        -- 9 Oct 2026, it said ""): FillBegunZone takes it once it does.
        if begun.zone == "" then begun.zone = nil end
        if not begun.zone then begunPending = guid end
    end

    meta.lastLogin = entry.lastLogin
    ns.ownGUID = guid
end
