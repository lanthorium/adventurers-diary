-- A completed cast, a received offer, and the user's observed recovery
-- can be kept from different signals. The chapter owns the dated record;
-- a known person's timeline refers back to it.
local _, ns = ...
local Journey = ns.Journey
local Resurrections = { list = "resurrections", row = "resurrection" }
ns.Resurrections = Resurrections

local function RetireName(record)
    if not record.recipientName then return end
    local ref = ns.History.Ref(record)
    if ref then ns.PublishedBook.InvalidateSource(record.me, ref, true) end
end

local function Remove(j, matches)
    local list = Journey.List(j, Resurrections.list)
    local changed
    for i = #list, 1, -1 do
        if matches(list[i]) then
            RetireName(list[i])
            table.remove(list, i)
            changed = true
        end
    end
    return changed
end

Journey.RegisterList(Resurrections.list, { cap = 160, onTrim = RetireName,
    forget = function(j, guid)
        Remove(j, function(record) return not guid or record.guid == guid end)
    end,
    prune = function(j, now)
        local cutoff = ns.Cutoff(now)
        Remove(j, function(record)
            return record.t < cutoff and (not record.guid or not ns.Diary.IsDiary(record.guid))
        end)
    end,
})

local function ForgetNames(names)
    if not names then return end
    local changed
    for _, j in pairs(ns.history.journey) do
        if Remove(j, function(record) return record.recipientName and names[record.recipientName:lower()] end) then
            changed = true
        end
    end
    Resurrections.ForgetPendingNames(names)
    if changed then Journey.Touch(); ns.Touch() end
end

ns.RegisterStore("unlinked resurrection recipients", function(_, names) ForgetNames(names) end, function(guid)
    local character = ns.Characters.Get(guid)
    if not character then return end
    local names = {}
    for _, name in ipairs(character.names) do
        if name.surname then names[ns.JoinName(name.first, name.surname):lower()] = true end
    end
    return names
end)

ns.Slash.RegisterNameForget(function(first, surname, add)
    for _, j in pairs(ns.history.journey) do
        for _, record in ipairs(Journey.List(j, Resurrections.list)) do
            local name = record.recipientName
            local key = name and name:lower()
            local a, b
            if key then a, b = key:match("^(%S+) (%S+)$") end
            if a == first and (not surname or surname == b) then
                add(name, function() ForgetNames({ [key] = true }) end)
            end
        end
    end
end)

function Resurrections.RecipientName(record, guid)
    return ns.Characters.FullName(guid or record.guid) or record.recipientName
end

ns.JourneyRecap.RegisterMoment("resurrection", { order = 26, list = Resurrections.list, readingOnly = true,
    timeOf = function(record) return record.recoveredAt or record.t end,
    excerpt = function(record) return "resurrection", Resurrections.RecipientName(record) end,
})

function Resurrections.Save(j, guid, given, recipientName, spellID)
    local where = ns.Where()
    local record = Journey.Append(j, Resurrections.list, { t = ns.Now(), guid = guid, given = given,
        recipientName = recipientName, me = recipientName and ns.ownGUID or nil, spellID = given and spellID or nil }, where)
    local row
    if record and guid then
        row = ns.Interactions.Add(guid, Resurrections.row, {
            time = record.t, where = where, session = false,
            context = { id = record.diaryRecordID, given = given, spellID = record.spellID },
        })
    end
    return record, row
end

function Resurrections.Recovered(record, row)
    local at = ns.Now()
    record.recovered, record.recoveredAt = true, at
    if row then row.context.recovered, row.context.recoveredAt = true, at end
    if record.guid then ns.Recent.Set("resurrect", record.guid) end
    Journey.Touch()
    ns.Touch()
end

function Resurrections.Reincarnated(j, spellID)
    Journey.Append(j, Resurrections.list, { reincarnated = true, recovered = true, spellID = spellID }, ns.Where())
end
