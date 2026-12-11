-- Resurrection occurrences for the development-only history.
local _, ns = ...
local History, Journey, Resurrections = ns.LifeHistory, ns.Journey, ns.Resurrections
local L, Fmt = ns.L, ns.Fmt
local Written = ns.UI.JourneyText.Written

History.RegisterKind("resurrection", function(fact)
    local data = fact.data
    if data.reincarnated then return Fmt(L["I returned to life with %s."], Resurrections.ReincarnationName(data)) end
    local name = data.name and Written(data.name)
    if data.given then
        return name and Fmt(L["I cast a resurrection spell for %s."], name)
            or L["I cast a resurrection spell."]
    end
    if data.recovered then
        return name and Fmt(L["%s brought me back to life."], name) or L["I was brought back to life."]
    end
    return name and Fmt(L["%s offered to bring me back to life."], name) or L["Someone offered to bring me back to life."]
end)

History.RegisterSource(function(owner, emit)
    local journey = Journey.For(owner)
    if not journey then return end
    for _, record in ipairs(Journey.List(journey, Resurrections.list)) do
        local key = ns.JourneyID(record.diaryRecordID)
        if key then
            local guid = ns.SafeGUID(record.guid)
            local name = Resurrections.RecipientName(record)
            local id = ("resurrection:%.0f"):format(key)
            local title = record.reincarnated and Resurrections.ReincarnationName(record)
                or record.given and L["A resurrection spell"] or record.recovered and L["A resurrection"]
                or L["A resurrection offer"]
            emit({ id = id, source = id, kind = "resurrection", owner = owner,
                experience = id, title = title, scene = id, at = record.recoveredAt or record.t,
                people = guid and name and { [guid] = Written(name) } or nil, places = History.Place(record.mapID),
                data = { name = name, given = record.given == true, recovered = record.recovered == true,
                    reincarnated = record.reincarnated == true, spellID = record.reincarnated and record.spellID } })
        end
    end
end)
