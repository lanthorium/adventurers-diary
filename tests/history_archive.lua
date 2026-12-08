local T = ...
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local addon = "AdventurersDiary_Archive"
local archiveDB, archiveCharDB, installed, loads
local at = mock.now - 45 * T.DAY

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = Copy(item) end
    return copy
end

local function Open(account, character, savedArchive, savedArchiveChar, unavailable, legacyArchive, legacyMain)
    mock.Reset()
    AdventurersDiaryDB, AdventurersDiaryCharDB = Copy(account), Copy(character)
    AdventurersDiaryArchiveDB, AdventurersDiaryArchiveCharDB = nil, nil
    archiveDB, archiveCharDB = Copy(savedArchive), Copy(savedArchiveChar)
    installed, loads = not unavailable, 0
    local loaded = {}
    local legacyName = "social_diary_archive"
    local metadata = C_AddOns.GetAddOnMetadata
    C_AddOns = setmetatable({}, { __index = C_AddOns })
    C_AddOns.GetAddOnMetadata = function(name, key)
        if legacyArchive and name == legacyName and key == "X-AdventurersDiary-Migration" then return "1" end
        if legacyMain and name == "social_diary" and key == "X-AdventurersDiary-Migration" then return "1" end
        return metadata(name, key)
    end
    C_AddOns.IsAddOnLoaded = function(name) return loaded[name] == true end
    C_AddOns.LoadAddOn = function(name)
        if legacyMain and name == "social_diary" then
            SocialDiaryDB, SocialDiaryCharDB = legacyMain.account, legacyMain.character
            loaded[name] = true
            mock.fire("ADDON_LOADED", name)
            return true
        end
        if legacyArchive and name == legacyName then
            if legacyArchive.disabled then return nil, "DISABLED" end
            SocialDiaryArchiveDB = legacyArchive.account
            SocialDiaryArchiveCharDB = legacyArchive.character
            loaded[name] = true
            mock.fire("ADDON_LOADED", name)
            return true
        end
        assert(name == addon)
        loads = loads + 1
        if not installed then return nil, "MISSING" end
        AdventurersDiaryArchiveDB, AdventurersDiaryArchiveCharDB = archiveDB, archiveCharDB
        loaded[name] = true
        mock.fire("ADDON_LOADED", addon)
        return true
    end
    local ns = T.Load(true)
    mock.SetUnit("player", T.F.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.ownGUID = T.F.SELF.guid
    return ns
end

local owner, friend = T.F.SELF.guid, T.F.FRIEND.guid
local ns = Open()
local route = ns.Journey.Begin(owner, at - 10, 15, 1412)
local quest = ns.Journey.Append(route, "questEpisodes", {
    t = at, questID = 601, cycle = 81, title = "The first title", state = "accepted",
}, { mapID = 1412 })
local ref = assert(ns.History.Ref(quest))
local original = assert(ns.HistoryRevisions.Current(owner))
local unchanged = ns.Journey.Append(route, "questEpisodes", {
    t = at + 2, questID = 602, cycle = 82, title = "An older quest with one version", state = "accepted",
}, { mapID = 1412 })
local unchangedRef = assert(ns.History.Ref(unchanged))
local recent = ns.Journey.Append(route, "questEpisodes", {
    t = mock.now - 1, questID = 603, cycle = 83, title = "A recent quest", state = "accepted",
}, { mapID = 1412 })
local recentRef = assert(ns.History.Ref(recent))
quest.title = "The corrected title"
local corrected = assert(ns.History.RecordRevision(owner, quest, "questEpisodes"))

local function OldQuery()
    return ns.History.Query(owner, {
        asKnownAt = original, subject = { kind = "quest", id = 601, cycle = 81 },
        from = at, to = at + 1,
    })
end

local function Save()
    ns.SaveDB()
    return Copy(AdventurersDiaryDB), Copy(AdventurersDiaryCharDB), Copy(AdventurersDiaryArchiveDB), Copy(AdventurersDiaryArchiveCharDB)
end

Section("normal loading and live history never require the companion")
Eq(loads, 0, "opening and recording do not load the archive")
Eq(ns.History.Resolve(owner, ref).record.title, "The corrected title", "current history is in the main book")
Eq(ns.History.ResolveAt(owner, ref, corrected).record.title, "The corrected title", "the active revision stays available")
Eq(loads, 0, "the archive is not needed for the current revision")
local staged = OldQuery()
Eq(staged.rows[1].record.title, "The first title", "the initial old read uses the retained record")
Eq(loads, 1, "an old revision request loads the optional companion")

Section("the original remains inline until a separate load confirms the companion copy")
local a1, c1, h1, p1 = Save()
local a2, c2, h2, p2 = Save()
ns = Open(a2, c2, nil, nil, true)
Eq(loads, 0, "opening with a missing companion is still lazy")
Eq(OldQuery().rows[1].record.title, "The first title", "repeated saves in one session never drop the inline original")
ns = Open(a1, c1, h1, p1)
Eq(loads, 0, "even a prepared companion stays unopened at login")
Eq(OldQuery().rows[1].record.title, "The first title", "a separately loaded copy confirms the old record")
local a3, c3, h3, p3 = Save()
ns = Open(a3, c3, h3, p3)
Eq(loads, 0, "moving a payload to the archive does not cause eager loading")
Eq(ns.History.Resolve(owner, ref).record.title, "The corrected title", "the current live occurrence remains available")
Eq(ns.History.ResolveAt(owner, recentRef, corrected).record.title, "A recent quest", "recent revisions remain inline")
Eq(loads, 0, "exact recent revision lookup needs no archive")
local _, current = ns.History.Version(owner, unchangedRef)
Eq(current, corrected, "checking the same old fact does not create a new revision")
Eq(loads, 0, "comparing an archived fact to live capture uses its verified digest")
local archived = OldQuery()
Eq(loads, 1, "the first qualifying old query opens the archive")
Eq(ns.History.ResolveAt(owner, unchangedRef, corrected).record.title, "An older quest with one version",
    "a single old revision also survives in the archive")
Eq(archived.rows[1].record.title, "The first title", "archived original survives a genuine reload")
Eq(archived.rows[1].knownFrom, original, "stable revision token survives the move")
Eq(archived.rows[1].knownUntil, corrected, "the closed interval keeps its original boundary")
archived.rows[1].record.title = "Caller edit"
Eq(OldQuery().rows[1].record.title, "The first title", "archived rows returned to readers are detached")

Section("subject recollection reads surviving archived assertions and tolerates missing payloads")
local function RecalledQuests(skip)
    if not ns.History.RetainedSubject then return {}, false end
    return ns.History.RetainedSubject(owner, { kind = "quest", id = 601 }, {
        domains = { questEpisodes = true }, skip = skip,
    })
end
local remembered, complete = RecalledQuests()
Check(complete and #remembered == 1, "the current archived subject has one surviving assertion")
Eq(remembered[1].record.title, "The corrected title", "recollection reads the latest assertion instead of every old revision")
remembered[1].record.title = "An edited copy"
Eq(RecalledQuests()[1].record.title, "The corrected title", "recollection cannot mutate the archive")
ns = Open(a3, c3, nil, nil, true)
remembered, complete = RecalledQuests({ [ref] = true })
Check(complete and #remembered == 0 and loads == 0, "a live source skips its archived copy without loading it")
remembered, complete = RecalledQuests()
Check(not complete and #remembered == 0, "a missing archive reports partial coverage")
local recentMemory, recentComplete = ns.History.RetainedSubject(owner, { kind = "quest", id = 603 })
Check(recentComplete and #recentMemory == 1, "an independently retained inline record still reads")
ns = Open(a3, c3, h3, p3)
Check(ns.History.EraseRevision(owner, ref), "the assertion can be erased through the existing history owner")
Eq(#RecalledQuests(), 0, "a subject read does not resurrect an erased assertion")

Section("legacy archive payloads migrate through the ordinary historical reader")
ns = Open(nil, nil, nil, nil, false, { account = h3, character = p3 }, { account = a3, character = c3 })
Eq(loads, 1, "the first legacy diary login transfers the archive without an older history request")
Eq(OldQuery().rows[1].record.title, "The first title", "an archived-only revision stays linked to its primary history")
local legacy = { account = { format = 1, owners = { untouched = {} } }, character = Copy(p3), disabled = true }
ns = Open(a3, c3, nil, nil, false, legacy)
Eq(loads, 0, "an already renamed main diary can still have a legacy archive")
Eq(OldQuery().reason, "historyArchiveUnavailable", "an unreadable legacy archive can be retried")
Eq(AdventurersDiaryArchiveCharDB, nil, "failed handoff does not create an empty competing archive")
legacy.disabled = false
mock.now = mock.now + 1
Eq(OldQuery().rows[1].record.title, "The first title", "older history reads through the legacy archive")
Check(AdventurersDiaryArchiveDB.owners.untouched, "the inactive account archive is transferred too")
AdventurersDiaryArchiveDB.owners.untouched = nil
Check(legacy.account.owners.untouched, "the old archive stays independent from new writes")
local am, cm, hm, pm = Save()
ns = Open(am, cm, hm, pm, false, { character = {} })
Eq(OldQuery().rows[1].record.title, "The first title", "a populated new archive works without the legacy payload")

Section("a legacy archive import must be written before inline history can be compacted")
ns = Open(a1, c1, nil, nil, false, { account = h1, character = p1 })
Eq(OldQuery().rows[1].record.title, "The first title", "the old primary still holds an inline copy")
local ai, ci, hi, pi = Save()
ns = Open(ai, ci, nil, nil, true)
local interrupted = OldQuery()
Eq(interrupted.status, "complete", "the imported archive cannot confirm persistence on the first save")
Eq(interrupted.rows[1].record.title, "The first title", "an interrupted save keeps the exact inline history")
ns = Open(ai, ci, hi, pi)
Eq(OldQuery().rows[1].record.title, "The first title", "the renamed archive is readable on a second load")
local ap, cp = Save()
ns = Open(ap, cp, nil, nil, true)
Eq(OldQuery().reason, "historyArchiveUnavailable", "the inline copy is compacted after confirming the renamed save")

Section("a missing companion reports unavailable and can recover")
ns = Open(a3, c3, nil, nil, true)
local names = ns.History.Subjects(owner, { asKnownAt = original, domain = "questEpisodes",
    kind = "quest", from = at, to = at + 1 })
Check(#names > 0 and names[1].id == 601, "browsing subject headers still works when archived bodies are unavailable")
Eq(loads, 0, "subject discovery does not load historical payloads")
Eq(ns.History.ResolveAt(owner, unchangedRef, corrected), nil, "a single old revision is loaded on demand")
local missing = OldQuery()
Eq(missing.status, "unavailable", "a missing referenced payload does not appear to be absent history")
Eq(missing.reason, "historyArchiveUnavailable", "the result identifies the source of the failure")
Eq(#missing.rows, 0, "the query with a missing payload supplies no misleading subset")
Eq(ns.History.Resolve(owner, ref).record.title, "The corrected title", "live reads survive archive failure")
local af, cf = Save()
ns = Open(af, cf, h3, p3)
Eq(OldQuery().rows[1].record.title, "The first title", "returning the companion data recovers the exact original")

local bad = Copy(p3)
local function Corrupt(value)
    if type(value) ~= "table" then return false end
    if value.title == "The first title" then value.title = "A corrupted copy"; return true end
    for _, item in pairs(value) do
        if Corrupt(item) then return true end
    end
end
Check(Corrupt(bad), "find the archived payload to corrupt")
ns = Open(a3, c3, h3, bad)
Eq(OldQuery().reason, "historyArchiveUnavailable", "a corrupt archived payload cannot be substituted")
Eq(ns.History.ResolveAt(owner, recentRef, corrected).record.title, "A recent quest",
    "unavailable archive data does not block unrelated history")
ns = Open(a3, c3, h3, p3)
local c = ns.History.Resolve(owner, unchangedRef).record
c.title = "A new correction"
local later = assert(ns.History.RecordRevision(owner, c, "questEpisodes"))
Eq(loads, 0, "committing a correction does not need the previous payload in memory")
Eq(ns.History.ResolveAt(owner, unchangedRef, later).record.title, "A new correction", "new correction is immediately readable")
Eq(ns.History.ResolveAt(owner, unchangedRef, corrected).record.title, "An older quest with one version",
    "the earlier archived revision keeps its literal content")

Section("switching scope and deletion cannot make an archived assertion reappear")
ns.Diary.Add(friend)
Check(ns.History.EraseRevision(owner, ref), "erase the old reference and active correction")
local ae, ce, he, pe = Save()
ns = Open(ae, ce, he, pe)
Eq(#OldQuery().rows, 0, "the erased revision cannot reappear through the archive")
Eq(loads, 0, "a tombstone needs no archive read")
ae.settings.shareDiary = true
ns = Open(ae, ce, he, pe)
Check(ns.diaryShared, "the other scope opens")
Eq(ns.History.ResolveAt(owner, ref, original), nil, "private revision tokens cannot cross into a shared book")
Eq(loads, 0, "a mismatched book never opens the archive")

Section("an older or missing primary can be replaced without consuming a newer companion")
ns = Open({}, {}, h3, p3)
Check(C_AddOns.LoadAddOn(addon), "simulate accessing a companion after the primary file was lost")
local _, _, hr, pr = Save()
ns = Open(a3, c3, hr, pr)
Eq(OldQuery().rows[1] and OldQuery().rows[1].record.title, "The first title",
    "saving with a missing primary does not delete payloads needed by its restored backup")

Section("a temporary mount failure can be retried")
ns = Open(a3, c3, h3, p3, true)
Eq(OldQuery().reason, "historyArchiveUnavailable", "the failed mount is visible")
installed = true
mock.now = mock.now + 2
Eq(OldQuery().rows[1] and OldQuery().rows[1].record.title, "The first title",
    "retrying a recovered mount opens the same historical record")

Section("a saved wipe still purges the companion if only the main file was written")
ns = Open(a3, c3, h3, p3)
ns.WipeData()
local wipedAccount, wipedChar = Save()
ns = Open(wipedAccount, wipedChar, h3, p3)
Check(C_AddOns.LoadAddOn(addon), "mount the unmodified companion after the interrupted write")
local _, _, unwrittenH, unwrittenP = Save()
ns = Open(a3, c3, unwrittenH, unwrittenP)
Eq(OldQuery().reason, "historyArchiveUnavailable", "a deliberate wipe physically removed old payloads")

Section("forgetting an owner saves the archive deletion even if the companion is missing")
ns = Open(a3, c3, h3, p3, true)
ns.ForgetEverywhere(owner)
local withoutOwnerAccount, withoutOwnerChar = Save()
ns = Open(withoutOwnerAccount, withoutOwnerChar, h3, p3)
Check(C_AddOns.LoadAddOn(addon), "mount the original companion after forgetting without it")
local _, _, remainingShared, remainingPrivate = Save()
ns = Open(a3, c3, remainingShared, remainingPrivate)
Eq(OldQuery().reason, "historyArchiveUnavailable", "the forgotten owner's payload was physically purged")
