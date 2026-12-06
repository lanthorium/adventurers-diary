-- Local discoveries and bystander moments on the character's own route.
-- Authored markers remain in JournalMemories, where their notes can be edited.
local _, ns = ...
local Journey = ns.Journey
local WorldMoments = {}
ns.WorldMoments = WorldMoments

local LIST = "worldMoments"
Journey.RegisterList(LIST, { retain = true, readNames = true,
    prune = function(j, now)
        for _, record in ipairs(Journey.Range(j, LIST, 0, ns.Cutoff(now))) do
            local winner, loser = record.winnerGUID, record.loserGUID
            if winner and not ns.Diary.IsDiary(winner) then record.winnerGUID = nil end
            if loser and not ns.Diary.IsDiary(loser) then record.loserGUID = nil end
            if record.winnerGUID ~= winner or record.loserGUID ~= loser then Journey.Revise(j, LIST, record) end
        end
    end,
    forget = function(j, guid)
        for _, record in ipairs(Journey.List(j, LIST)) do
            if not guid or record.winnerGUID == guid then record.winnerGUID = nil end
            if not guid or record.loserGUID == guid then record.loserGUID = nil end
        end
    end,
})

function WorldMoments.Add(j, record, where)
    record.zone, record.subZone = where.zone, where.subZone
    local saved = Journey.Append(j, LIST, record, where)
    if saved then ns.Sittings.Note(j, saved.t) end
    return saved
end

function WorldMoments.Recent(j, from, to)
    return Journey.Range(j, LIST, from, to)
end

ns.JourneyRecap.RegisterMoment("worldMoment", { order = 79, list = LIST, field = "worldMoment", rank = 5.5, light = true,
    chapterEvidence = function(record, journey) return WorldMoments.FishingChapter(record, journey) end,
    moment = function(_, record)
        if record.kind == "announcement" and record.source ~= "nearby" then return end
        if record.kind == "fishingExtravaganza" and record.state ~= "fished" then return end
        return { kind = "worldMoment", t = record.t, worldMoment = record }, record.mapID, record.x, record.y
    end,
    gather = function(j, from, to, e, ctx)
        local moments = e.worldMoments
        for _, record in ipairs(Journey.Range(j, LIST, from, to)) do
            if record.kind ~= "fishingExtravaganza" or record.state ~= "superseded" then
                moments[#moments + 1] = record
            end
        end
        if not j.test and ctx.me then
            for _, note in ipairs(ns.JournalMemories.EncounterNotes(ctx.me, from, to)) do
                if note.marker and note.x and note.y then
                    moments[#moments + 1] = { kind = "marked", t = note.at, mapID = note.mapID,
                        x = note.x, y = note.y, subject = note.subject, subZone = note.subZone,
                        zone = note.zone, rec = note }
                end
            end
        end
    end,
    searchTerms = function(record, add)
        if record.name then add(record.name) end
        local eventName = WorldMoments.EventNames[record.worldEvent]
        if eventName and eventName ~= record.name then add(eventName) end
        if record.kind == "announcement" then add(record.title) end
        if record.kind == "fishingExtravaganza" then add(ns.L["Stranglethorn Fishing Extravaganza"]) end
        if record.kind == "faireTalk" then add(ns.L["Darkmoon Faire"]) end
        if record.kind == "noblegardenEgg" then add(ns.L["Noblegarden"]) end
        if record.kind == "violetDust" then add(ns.L["Violet dust at the campfire"]) end
    end,
})
