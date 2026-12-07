-- Each participant has one exact fact. A single emote by the player can
-- gather more than one participant without tying their retention together.
local _, ns = ...
local Journey = ns.Journey
local Play = { list = "sharedPlay", row = "shared_play" }
ns.SharedPlay = Play

local function Remove(journey, matches)
    local records = Journey.List(journey, Play.list)
    for i = #records, 1, -1 do
        if matches(records[i]) then table.remove(records, i) end
    end
end

Play.history = Journey.RegisterList(Play.list, {
    cap = 200,
    forget = function(journey, guid)
        Remove(journey, function(record) return not guid or record.guid == guid end)
    end,
    prune = function(journey, now)
        local cutoff = ns.Cutoff(now)
        Remove(journey, function(record)
            return record.t < cutoff and not ns.Diary.IsDiary(record.guid)
        end)
    end,
})
ns.JourneyRecap.RegisterMoment(Play.row, { order = 28, list = Play.list, readingOnly = true })

function Play.SamePlace(a, b)
    if a.instanceID or b.instanceID then
        return a.instanceID ~= nil and a.instanceID == b.instanceID and a.zone == b.zone
    end
    if not a.mapID or a.mapID ~= b.mapID or a.subZone ~= b.subZone then return false end
    if a.x and a.y and b.x and b.y then
        return math.abs(a.x - b.x) <= 0.003 and math.abs(a.y - b.y) <= 0.003
    end
    return true
end

function Play.Thanked(guid, where)
    local journey = Journey.Kept()
    if not journey or ns.InBattleground() or not (where.mapID or where.instanceID) then return end
    local now = ns.Now()
    for _, record in ipairs(Journey.Range(journey, Play.list, now, now + 1)) do
        if record.guid == guid and record.kind == "thank" and Play.SamePlace(record, where) then return end
    end
    Journey.Append(journey, Play.list, { t = now, guid = guid, kind = "thank",
        instanceID = where.instanceID, subZone = where.subZone, zone = where.zone }, where)
end

function Play.Save(journey, cue, partner, guid)
    local now, where = ns.Now(), cue.where
    local rows = ns.Interactions.For(guid) or {}
    for i = #rows, 1, -1 do
        local row = rows[i]
        if row.time < now - 120 then break end
        if row.type == Play.row and row.me == ns.ownGUID and row.context and row.context.kind == cue.kind
            and Play.SamePlace(row, where) then return end
    end
    local record = Journey.Append(journey, Play.list, { t = now, guid = guid,
        kind = cue.kind, directed = cue.mode == "directed", yourAt = cue.at, theirAt = partner.at, gathering = cue.id,
        instanceID = where.instanceID, subZone = where.subZone, zone = where.zone,
    }, cue.spot)
    cue.id, cue.sceneAt = cue.id or record.diaryRecordID, cue.sceneAt or record.t
    ns.Interactions.Add(guid, Play.row, { time = now, where = where,
        context = { kind = cue.kind, id = cue.id, at = cue.sceneAt, source = record.diaryRecordID } })
end
