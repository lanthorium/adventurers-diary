-- An eyewitness link has a dated line on that person's page.
local _, ns = ...
local G, L, Fmt = ns.Gathering, ns.L, ns.Fmt
local diary = ns.UI.YourDiary
local SPAN = 10 * 60

local function Label(encounter)
    local subZone = encounter.subZone or encounter.rec.subZone
    if subZone == "" then subZone = nil end
    local map = encounter.mapID
    local place = subZone or (map and ns.MapName(map))
    local where = place and place ~= "" and ns.ZoneIn(not subZone and map or nil, place)
    if encounter.skill == "herbalism" then
        return where and Fmt(L["Crossed paths while gathering herbs %s##zone"], where)
            or L["Crossed paths while gathering herbs"]
    end
    return where and Fmt(L["Crossed paths while mining %s##zone"], where)
        or L["Crossed paths while mining"]
end

ns.UI.Journal.RegisterPersonEntries(function(guid, into)
    local journey, latest = ns.Journey.Mine(), {}
    if not journey then return end
    for _, encounter in ipairs(G.EncountersWith(journey, guid)) do
        local at, rec, node = encounter.t, encounter.rec, encounter.node
        local groupKey = encounter.skill .. ":" .. tostring(encounter.mapID)
        local group = latest[groupKey]
        local sitting = ns.Sittings.At(journey, at)
        local sittingID = sitting and (sitting.id or sitting.from)
        local day = ns.DayStart(at)
        if not group or at - group.first > SPAN or group.sitting ~= sittingID or day ~= group.day then
            group = { first = at, sitting = sittingID, day = day,
                key = "gathering:" .. tostring(rec.diaryRecordID) .. ":" .. node }
            latest[groupKey], into[#into + 1] = group, group
        end
        group.time, group.text = at, Label(encounter)
        group.open = function() return diary.OpenGatheringEncounter(rec, node) end
    end
end)
