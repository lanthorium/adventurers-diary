-- SPDX-License-Identifier: GPL-3.0-or-later
-- Account-wide appearance and local review only. Diary storage is independent.
local _, ns = ...
local C = ns.Cartography
local Store = {}
C.Store = Store

local listeners = setmetatable({}, { __mode = "k" })
local readOnly = { preferred = "auto", bindings = {}, readOnly = true }

function Store.Get()
    local db = _G.AdventurersDiaryCartographyDB
    local legacy = ns.LegacyDiary
    if legacy.Vacant(db) then
        local loaded = legacy.Load(legacy.diary)
        if loaded == false then return readOnly end
        if loaded then
            db = legacy.Candidate(db, SocialDiaryCartographyDB)
            _G.AdventurersDiaryCartographyDB = db
        end
    end
    if db == nil then
        db = { schema = C.SCHEMA, preferred = "auto", bindings = {} }
        _G.AdventurersDiaryCartographyDB = db
    end
    if type(db) ~= "table" or db.schema ~= C.SCHEMA or type(db.bindings) ~= "table" then
        return readOnly
    end
    return db
end

function Store.Preferred()
    local value = Store.Get().preferred
    return C.Style(value) and value or "auto"
end

function Store.Subscribe(owner, callback)
    listeners[owner] = callback
end

local function Changed()
    for owner, callback in pairs(listeners) do callback(owner) end
end

function Store.SetPreferred(value)
    if value ~= "auto" and not C.Style(value) then return false, "invalid-style" end
    local db = Store.Get()
    if db.readOnly then return false, "future-or-invalid-settings" end
    if db.preferred ~= value then
        db.preferred = value
        Changed()
    end
    return true
end

function Store.Bind(pack, context, checks)
    if not (checks and checks.geometry and checks.position and checks.labels
        and checks.nativeViewed and checks.referenceViewed) then return false, "review-incomplete" end
    local valid, reason = C.Packs.CanReview(pack, context)
    if not valid then return false, reason end
    local db = Store.Get()
    if db.readOnly then return false, "future-or-invalid-settings" end
    db.bindings[tostring(context.mapID)] = {
        pack = pack.id,
        revision = pack.revision,
        signature = context.signature,
        attestation = "user-reviewed",
        reviewedAt = ns.Now(),
    }
    Changed()
    return true
end

function Store.Unbind(mapID)
    local db = Store.Get()
    if db.readOnly then return false end
    local key = tostring(mapID)
    if db.bindings[key] ~= nil then
        db.bindings[key] = nil
        Changed()
    end
    return true
end
