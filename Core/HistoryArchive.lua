-- Historical payloads are copied to a separate SavedVariables file. The
-- inline copy stays authoritative until a subsequent load confirms it.
local _, ns = ...
local Archive = {}
ns.HistoryArchive = Archive

local ADDON = "AdventurersDiary_Archive"
local FORMAT, COLD_DAYS = 1, 30
local attached = setmetatable({}, { __mode = "k" })
local imported = setmetatable({}, { __mode = "k" })
local failedAt
local legacyChecked, legacyFailedAt

local function EnvelopeName()
    return ns.diaryShared and "AdventurersDiaryArchiveDB" or "AdventurersDiaryArchiveCharDB"
end

local function ImportLegacyStore(destination, source)
    local store, copied = ns.LegacyDiary.Candidate(destination, source)
    -- The renamed file has not persisted a copy yet. Even a matching old
    -- payload cannot confirm persistence in the new archive this session.
    if copied and type(store) == "table" then imported[store] = true end
    return store
end

local function ImportLegacyArchives()
    if legacyChecked then return true end
    local legacy = ns.LegacyDiary
    if legacy.Vacant(AdventurersDiaryArchiveDB) or legacy.Vacant(AdventurersDiaryArchiveCharDB) then
        local now = ns.Now()
        if legacyFailedAt == now then return false end
        local loaded = legacy.Load(legacy.archive)
        if loaded == false then legacyFailedAt = now; return false end
        if loaded then
            AdventurersDiaryArchiveDB = ImportLegacyStore(AdventurersDiaryArchiveDB, SocialDiaryArchiveDB)
            AdventurersDiaryArchiveCharDB = ImportLegacyStore(AdventurersDiaryArchiveCharDB, SocialDiaryArchiveCharDB)
        end
    end
    legacyChecked = true
    return true
end

local function Erased(journal, ref)
    local parent = ref:match("^(trade:%d+):given:%d+$") or ref:match("^(trade:%d+):received:%d+$")
    local fact, trade = journal.facts[ref], journal.facts[parent]
    return (fact and (fact.erased or fact.redacted)) or (trade and (trade.erased or trade.redacted))
end

-- A primary restored from an earlier backup may refer to fewer epochs.
-- Only recorded deletions authorize removing archive data.
local function Purge(store, root)
    local meta = ns.db.meta
    local wipedBefore = ns.JourneyID(meta.archiveWipedBefore)
    local forgotten = type(meta.archiveForgottenEpochs) == "table" and meta.archiveForgottenEpochs
    for owner, epochs in pairs(store.owners) do
        local live = root.owners and root.owners[owner]
        if type(epochs) == "table" then
            for epoch, refs in pairs(epochs) do
                if (wipedBefore and ns.JourneyID(epoch) and epoch < wipedBefore) or (forgotten and forgotten[epoch]) then
                    epochs[epoch] = nil
                elseif live and live.epoch == epoch and type(refs) == "table" then
                    for ref in pairs(refs) do
                        if type(ref) == "string" and Erased(live, ref) then refs[ref] = nil end
                    end
                end
            end
            if not next(epochs) then store.owners[owner] = nil end
        end
    end
end

local function Open(request)
    if ns.dbReadOnly or not ns.history then return end
    local api = C_AddOns
    if not api or type(api.IsAddOnLoaded) ~= "function" then return end
    if not api.IsAddOnLoaded(ADDON) then
        if not request or type(api.LoadAddOn) ~= "function" then return end
        local now = ns.Now()
        if failedAt and now == failedAt then return end
        local ok, loaded = pcall(api.LoadAddOn, ADDON)
        if not ok or not loaded or not api.IsAddOnLoaded(ADDON) then failedAt = now; return end
        failedAt = nil
    end
    local name = EnvelopeName()
    if not ImportLegacyArchives() and ns.LegacyDiary.Vacant(_G[name]) then return end
    local store = _G[name]
    if store == nil then
        store = { format = FORMAT, owners = {} }
        _G[name] = store
    end
    if type(store) ~= "table" or store.format ~= FORMAT or type(store.owners) ~= "table" then return end
    -- Entries written this session cannot confirm their own persistence.
    if not attached[store] then attached[store] = setmetatable({}, { __mode = "k" }) end
    return store
end

function Archive.ImportLegacy()
    local legacy = ns.LegacyDiary
    if legacy.Installed(legacy.archive) then Open(true) end
end

local function Fact(store, owner, epoch, ref, create)
    local epochs = store.owners[owner]
    if epochs == nil and create then epochs = {}; store.owners[owner] = epochs end
    if type(epochs) ~= "table" then return end
    local refs = epochs[epoch]
    if refs == nil and create then refs = {}; epochs[epoch] = refs end
    if type(refs) ~= "table" then return end
    local versions = refs[ref]
    if versions == nil and create then versions = {}; refs[ref] = versions end
    if type(versions) == "table" then return versions end
end

function Archive.Signature(value)
    return ns.PublishedBook.Signature(value, nil, false, true)
end

function Archive.Request(at)
    if type(at) == "number" and at < ns.Now() - COLD_DAYS * ns.DAY then Open(true) end
end

function Archive.Read(owner, journal, ref, version, validRecord)
    local store = Open(true)
    local versions = store and Fact(store, owner, journal.epoch, ref)
    local copies = versions and versions[version.knownFrom]
    local record = type(copies) == "table" and copies[version.archive]
    if type(record) == "table" and validRecord(record) and Archive.Signature(record) == version.archive then return record end
end

function Archive.Save(root, same)
    local store = Open(false)
    if not store then return end
    -- Reapply recorded deletions when only the main file could have been
    -- saved during a previous forget operation.
    Purge(store, root)
    local written = attached[store]
    local cutoff = ns.Now() - COLD_DAYS * ns.DAY
    for owner, journal in pairs(root.owners or {}) do
        for ref, fact in pairs(journal.facts) do
            local versions = fact.versions or {}
            for _, version in ipairs(versions) do
                local state = version.state
                if state and not version.archive and state.at < cutoff then
                    local saved = Fact(store, owner, journal.epoch, ref, true)
                    if saved then
                        local copies = saved[version.knownFrom]
                        if copies == nil then copies = {}; saved[version.knownFrom] = copies end
                        if type(copies) == "table" then
                            local digest = Archive.Signature(state.record)
                            local previous = copies[digest]
                            if not ns.HistoryRevisions.PlainRecord(previous) or Archive.Signature(previous) ~= digest then
                                copies[digest] = state.record
                                written[state.record] = true
                            elseif not imported[store] and not written[previous] and same(previous, state.record) then
                                version.archive = digest
                                state.record = state.precision == "visitSpans" and { spans = state.record.spans } or {}
                            end
                        end
                    end
                end
            end
        end
    end
end

function Archive.ForgetOwner(epoch)
    local meta = ns.db.meta
    if type(meta.archiveForgottenEpochs) ~= "table" then meta.archiveForgottenEpochs = {} end
    meta.archiveForgottenEpochs[epoch] = true
end

function Archive.Forget(root)
    local store = Open(true)
    if store then Purge(store, root) end
end
