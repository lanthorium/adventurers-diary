-- Gathering is an observed visit to a place, with cast attempts and the
-- yield the loot receipt established. A blocked attempt keeps its spawn
-- identity so the diary can distinguish retries from separate nodes.
local _, ns = ...
local Gathering = {}
ns.Gathering = Gathering

local Journey = ns.Journey
local LIST = "gathering"
local COMPANION_LIST = "companionGathering"
local SITE_RADIUS, AWAY_RADIUS = 22, 55
local RARE_QUALITY = 3

-- Named extras and Scarce materials in Forever. The list only highlights an
-- item after the node and receipt have been matched. It gives neither a loot
-- table nor a drop chance. Use IDs so the player's language makes no difference.
local SPECIAL_YIELD = {
    mining = {
        [774] = true, [818] = true, [1206] = true, [1210] = true, [1529] = true, [1705] = true, -- early gems
        [3864] = true, [7909] = true, [7910] = true, -- Citrine, Aquamarine, Star Ruby
        [9262] = true, [11382] = true, [11754] = true, -- Black Vitriol, Blood of the Mountain, Black Diamond
        [12361] = true, [12363] = true, [12364] = true, [12799] = true, [12800] = true, -- thorium gems
        [249391] = true, [249425] = true, [249426] = true, -- Pyrite, Bauxite, Pitchblende
    },
    herbalism = {
        [2452] = true, [8153] = true, [13468] = true, [19726] = true, [248822] = true, -- Swiftthistle through Death Lotus
        [249399] = true, [249424] = true, [249274] = true, -- Frilled Lichen, Rosecap, Stranglevine
        [268417] = true, [268418] = true, -- Unusual and Scarce Herb Seeds
    },
    skinning = { [249427] = true, [249428] = true, [249429] = true }, -- Pristine Leather, Hide and Scale
}

Journey.RegisterList(LIST, {
    retain = true,
    prune = function(j, now)
        local cutoff = ns.Cutoff(now)
        for _, rec in ipairs(j[LIST] or {}) do
            if rec.killBy and rec.t < cutoff and not ns.Diary.IsDiary(rec.killBy) then rec.killBy = nil end
            Gathering.ForgetContestPlayers(rec, function(guid, at)
                return at < cutoff and not ns.Diary.IsDiary(guid)
            end)
        end
    end,
    forget = function(j, guid)
        for _, rec in ipairs(j[LIST] or {}) do
            if guid == nil or rec.killBy == guid then rec.killBy = nil end
            if Gathering.ForgetContestPlayers(rec, function(person) return not guid or person == guid end) then
                Journey.Revise(j, LIST, rec)
            end
        end
    end,
})

function Gathering.List(j)
    return Journey.List(j, LIST)
end

local function RetireCompanionCast(rec)
    local ref = ns.History.Ref(rec)
    if ref and ns.SafeGUID(rec.me) then
        ns.PublishedBook.InvalidateSource(rec.me, ref, true)
    end
end

local function DropCompanionCasts(j, discard)
    local list = Journey.List(j, COMPANION_LIST)
    local kept = 0
    for _, rec in ipairs(list) do
        if discard(rec) then
            RetireCompanionCast(rec)
        else
            kept = kept + 1
            list[kept] = rec
        end
    end
    for i = #list, kept + 1, -1 do list[i] = nil end
end

Journey.RegisterList(COMPANION_LIST, {
    cap = 512,
    keepPastCap = function(rec) return ns.Diary.IsDiary(rec.guid) end,
    onTrim = RetireCompanionCast,
    prune = function(j, now)
        local cutoff = ns.Cutoff(now)
        DropCompanionCasts(j, function(rec) return rec.t < cutoff and not ns.Diary.IsDiary(rec.guid) end)
    end,
    forget = function(j, guid)
        DropCompanionCasts(j, function(rec) return guid == nil or rec.guid == guid end)
    end,
})

function Gathering.NoteCompanion(j, rec, where)
    local at = ns.Now()
    local list = Journey.List(j, COMPANION_LIST)
    for i = #list, 1, -1 do
        local prior = list[i]
        if at - prior.t > 15 then break end
        if prior.guid == rec.guid and ((rec.cast and prior.cast == rec.cast)
            or (rec.line and prior.line == rec.line and prior.itemID == rec.itemID)) then return end
    end
    rec.me, rec.t = ns.ownGUID, at
    Journey.Append(j, COMPANION_LIST, rec, where)
end

ns.JourneyRecap.RegisterMoment("companion-gathering", {
    order = 72.5, list = COMPANION_LIST, readingOnly = true,
    contextOnly = function() return true end,
})

function Gathering.History(j, rec)
    local list = {}
    if rec.site then
        for _, item in ipairs(Gathering.List(j)) do
            if item.site == rec.site and not (item.custom and item.custom.hidden) then
                list[#list + 1] = ns.Custom.Read(item)
            end
        end
    end
    return #list > 0 and list or { rec }
end

function Gathering.RareQuality(quality)
    return type(quality) == "number" and quality >= RARE_QUALITY
end

function Gathering.NotableYield(rec, item)
    local special = SPECIAL_YIELD[rec.skill]
    return (special and special[item.itemID]) or Gathering.RareQuality(item.quality or ns.Timeline.Quality(item.link))
end

function Gathering.HasNotableYield(rec)
    for _, item in ipairs(rec.yield or {}) do
        if Gathering.NotableYield(rec, item) then return true end
    end
    return false
end

-- Older visits have flat danger fields. A new visit keeps one coherent
-- encounter so timing, the attacker and the outcome are from the same fight.
function Gathering.Encounter(rec)
    return rec.encounter or rec
end

local function Severity(encounter, includeTiming)
    if encounter.death then return 10 end
    if encounter.escape then return 8 end
    if encounter.retreat then return 7 end
    if includeTiming and (encounter.started or encounter.combatAfter or encounter.duringCombat) then return 6 end
    return 0
end

-- A successful pick as combat actually begins can tell its own story.
-- Other timing is kept as context unless the fight had a verified outcome.
function Gathering.DangerScore(rec)
    local encounter = Gathering.Encounter(rec)
    local overlap = encounter.duringCast and rec.outcome == "gathered"
    return math.max(Severity(encounter), overlap and 6 or 0)
end

function Gathering.RecoveryScore(rec)
    local recovery = rec.recovery
    if not recovery then return 0 end
    return math.max(Severity(recovery), recovery.returned and 7 or 0)
end

function Gathering.Score(rec)
    local danger = math.max(Gathering.DangerScore(rec), Gathering.RecoveryScore(rec))
    if danger >= 7 then return danger end
    if rec.exactReturn or Gathering.HasNotableYield(rec) then return 6 end
    if danger > 0 or rec.leftBehind then return 6 end
    if rec.early or (rec.activeThreat and rec.activeThreat > 0) then return 5 end
    if rec.secondary or rec.first or rec.firstBeast or rec.killBy then return 4 end
    if rec.contests and (rec.outcome ~= "witnessed" or #Gathering.ContestEntries(rec) > 0) then return 3 end
    return rec.visit == 2 and 3 or 0
end

function Gathering.Highlight(rec)
    return Gathering.Score(rec) > 0
end

function Gathering.StoryReturn(rec, link)
    local recovery = rec.recovery
    return rec.outcome == "gathered" and recovery and recovery.returned
        and (recovery.sameVein or Severity(recovery) > 0 or (link and link.after and link.call ~= nil))
end

function Gathering.StoryScore(rec, link)
    if Gathering.StoryReturn(rec, link) then return 85 end
    local danger = Gathering.DangerScore(rec)
    if danger == 10 then return 84 end
    if danger > 0 or (link and link.call) then return 75 end
    if Gathering.HasNotableYield(rec) then return 55 end
    return 0
end

local function MapScore(rec, link)
    local rank = Gathering.Score(rec)
    return link and math.max(rank, 9) or rank
end

function Gathering.Lead(records, links, scoreOf)
    local lead, score = nil, 0
    scoreOf = scoreOf or MapScore
    for _, rec in ipairs(records or {}) do
        local link = links and links[rec]
        local rank = scoreOf(rec, link)
        local earlier = lead and Gathering.Encounter(lead)
        local recovery = rec.recovery and (Gathering.RecoveryScore(rec) > 0 or (link and link.after))
        local completes = earlier and recovery
            and rec.recovery.t == (earlier.started and earlier.t or earlier.fightAt)
            and (not earlier.started or rec.recovery.started == earlier.started)
        if rank > score or (rank == score and completes) then lead, score = rec, rank end
    end
    return lead
end

local function DistanceSquared(a, b)
    if a.mapID ~= b.mapID or not a.mapID then return false end
    if a.world ~= nil and b.world ~= nil and a.world ~= b.world then return false end
    if a.wx and b.wx and a.wy and b.wy and a.world ~= nil and a.world == b.world then
        return (a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2
    end
    if a.x and a.y and b.x and b.y then
        local width, height = Journey.MapYards(a.mapID)
        if width and height then
            return ((a.x - b.x) * width) ^ 2 + ((a.y - b.y) * height) ^ 2
        end
    end
end

function Gathering.Nearby(a, b)
    local squared = DistanceSquared(a, b)
    return squared and squared <= SITE_RADIUS ^ 2
end

local function FightLink(j, rec, fight, after, ctx)
    if not (fight and fight.started and fight.t) then return nil end
    local map = fight.mapID or rec.mapID
    local call = ns.CloseCalls.Match(j, fight.started, fight.t, map)
    if call and not fight.mapID and not Gathering.Nearby(rec, call.customOf or call) then call = nil end
    local aid = ctx and fight.mapID and ns.Witnesses.AidForFight(ctx, fight.started, fight.t, fight.mapID)
    if call or aid then return { call = call, aid = aid, after = after } end
end

function Gathering.FightLink(j, rec, ctx)
    return FightLink(j, rec, rec.recovery, true, ctx) or FightLink(j, rec, rec.encounter, false, ctx)
end

local function SameSite(a, b)
    if a.skill ~= b.skill or not Gathering.Nearby(a, b) then return false end
    if a.sourceID and b.sourceID then return a.sourceID == b.sourceID end
    if a.subject and b.subject then return a.subject == b.subject end
    return a.subZone and a.subZone == b.subZone
end

function Gathering.Away(origin, point)
    if origin.mapID and point.mapID and origin.mapID ~= point.mapID then return true end
    local squared = DistanceSquared(origin, point)
    return squared and squared >= AWAY_RADIUS ^ 2
end

local function LeftBetween(j, rec, since, untilAt)
    local segments = Journey.All(j)
    for i = #segments, 1, -1 do
        local seg = segments[i]
        if seg.to <= since then break end
        if seg.from > since and seg.to < untilAt then
            if seg.kind == "flight" or seg.kind == "boat" or seg.kind == "dungeon" or Gathering.Away(rec, seg) then return true end
            if seg.kind == "road" and seg.mapID == rec.mapID then
                local points = Journey.Points(seg)
                for k = 1, #points - 1, 2 do
                    if Gathering.Away(rec, { mapID = seg.mapID, x = points[k], y = points[k + 1] }) then return true end
                end
            end
        end
    end
    return false
end

local function Earlier(j, rec)
    local list = Gathering.List(j)
    for i = #list, 1, -1 do
        local other = list[i]
        if other.outcome ~= "witnessed" and other.t <= rec.t and SameSite(other, rec) then return other end
    end
end

function Gathering.Note(j, at, outcome, exact)
    local prev = at.sameAs or Earlier(j, at)
    local after = prev and (prev.last or prev.t)
    local left = prev and (at.departedFrom == prev or LeftBetween(j, prev, after, at.t))
    local separate = prev and (left or at.t - after >= ns.Sittings.GAP)
    local sameCarcass = prev and at.sameAs == prev
    local rec = prev and not separate and (at.skill ~= "skinning" or sameCarcass) and prev
    if not rec then
        local id = prev and prev.site or (j.nextGatheringSite or 1)
        if not prev then j.nextGatheringSite = id + 1 end
        rec = Journey.Append(j, LIST, {
            t = at.t, last = at.t, level = at.level, skill = at.skill, subZone = at.subZone,
            subject = at.subject, sourceID = at.sourceID, early = at.early,
            wx = at.wx, wy = at.wy, world = at.world, site = id,
            visit = prev and (prev.visit or 1) + (separate and 1 or 0) or 1,
            siteReturns = prev and prev.siteReturns,
            attempts = 0, taps = 0, yield = {},
        }, at)
        if left then
            rec.siteReturns = (rec.siteReturns or 0) + 1
            rec.returns = rec.siteReturns
            if exact then
                rec.exactReturn, rec.exactReturns = true, (at.previousExactReturns or 0) + 1
            end
        end
    end
    rec.last = math.max(rec.last, at.t)
    if outcome == "gathered" then
        if rec.taps == 0 then rec.attempts = rec.attempts + 1 end
        rec.taps = rec.taps + 1
        rec.gatheredAt, rec.harvestFight = at.completed or at.t, at.harvestFight
        rec.outcome = "gathered"
    else
        rec.attempts = rec.attempts + 1
        rec.outcome = rec.outcome or outcome
        rec.interruptions = (rec.interruptions or 0) + (outcome == "interrupted" and 1 or 0)
    end
    Gathering.Context(rec, at)
    return rec
end

-- A movement sample can show the player leaving before the client sends
-- a cast result. If success for that cast arrives, it settles the attempt.
function Gathering.FinishAttempt(rec, at)
    rec.taps, rec.outcome, rec.gatheredAt = (rec.taps or 0) + 1, "gathered", at.completed
    rec.harvestFight, rec.leftBehind = at.harvestFight, nil
    Gathering.Context(rec, at)
end

function Gathering.NoteContest(j, rec, guid, at, reason, place)
    rec.contests = rec.contests or {}
    if rec.contests[guid] then return end
    rec.contests[guid] = { at = at, reason = reason, subject = place.subject,
        mapID = place.mapID, x = place.x, y = place.y, subZone = place.subZone }
    Gathering.CaptureNearby(rec.contests[guid])
    Journey.Revise(j, LIST, rec)
end

function Gathering.Context(rec, at)
    rec.subject, rec.sourceID = rec.subject or at.subject, rec.sourceID or at.sourceID
    rec.foe = rec.foe or at.foe
    if at.highestFoe then rec.highestFoe = math.max(rec.highestFoe or 0, at.highestFoe) end
    if at.activeThreat then rec.activeThreat = math.max(rec.activeThreat or 0, at.activeThreat) end
    rec.killBy = rec.killBy or at.killBy
    local incoming, old = at.encounter, Gathering.Encounter(rec)
    if incoming and (old.started == incoming.started or Severity(incoming, true) >= Severity(old, true)) then
        if old.started == incoming.started then
            incoming.combatAfter = incoming.combatAfter or old.combatAfter
            incoming.duringCombat = incoming.duringCombat or old.duringCombat
            incoming.duringCast = incoming.duringCast or old.duringCast
        end
        rec.encounter = incoming
    elseif not incoming and at.startedInCombat then
        rec.duringCombat = true
    end
    if at.recovery then
        local prior = rec.recovery
        if not prior or (prior.t == at.recovery.t and prior.started == at.recovery.started)
            or Severity(at.recovery, true) > Severity(prior, true) then rec.recovery = at.recovery end
    end
    if rec.outcome ~= "gathered" and at.leftBehind then rec.leftBehind = true end
    Journey.Touch()
end

local function First(j, key)
    local previous = j.gatheringMaterials
    if not previous then previous = {}; j.gatheringMaterials = previous end
    if previous[key] then return false end
    previous[key] = true
    Journey.Touch()
    return true
end

function Gathering.Species(j, rec)
    if rec.skill == "skinning" and rec.outcome == "gathered" and rec.sourceID
        and First(j, "beast:" .. rec.sourceID) then rec.firstBeast = true end
end

function Gathering.Loot(j, at, name)
    return Journey.Append(j, LIST, { t = at.t, skill = "loot", subject = name,
        subZone = at.subZone, level = at.level, yield = {} }, at)
end

function Gathering.Yield(j, rec, itemID, name, link, count, quality)
    local found
    for _, item in ipairs(rec.yield) do
        if item.itemID == itemID then found = item; break end
    end
    if found then
        found.count = found.count + count
        found.quality = found.quality or quality
    else
        found = { itemID = itemID, name = name, link = link, count = count, quality = quality }
        if #rec.yield >= 12 and not Gathering.NotableYield(rec, found) then return end
        rec.yield[#rec.yield + 1] = found
    end
    if rec.skill ~= "loot" and First(j, rec.skill .. ":" .. itemID) then
        rec.first, found.first = true, true
        return true
    end
    Journey.Touch()
end

local function TimeOf(rec) return rec.gatheredAt or rec.t end

ns.JourneyRecap.RegisterMoment("gathering", {
    timeOf = TimeOf,
    order = 72, list = LIST, entry = "gatheringLead", field = "gather", rank = 5, light = true, outingActivity = true,
    chapterEvidence = function(rec)
        local name = rec.skill == "herbalism" and ns.L["Herbalism"] or rec.skill == "mining" and ns.L["Mining"]
            or rec.skill == "skinning" and ns.L["Skinning"]
        if rec.outcome == "gathered" and rec.skill and rec.skill ~= "loot" then
            return { kind = "profession", key = "profession:" .. rec.skill, id = rec.diaryRecordID or rec.t,
                name = name, gathering = true }
        end
    end,
    gather = function(j, a, b, e, ctx)
        local featured, links = {}, {}
        e.gathering, e.gatheringLead, e.gatheringContests = {}, {}, {}
        for _, raw in ipairs(Gathering.List(j)) do
            local at = TimeOf(raw)
            local rec = at >= a and at < b and ns.Custom.Read(raw)
            if rec then
                e.gathering[#e.gathering + 1] = rec
                links[rec] = Gathering.FightLink(j, rec, ctx)
                if Gathering.HasNotableYield(rec) then featured[#featured + 1] = rec end
            end
            if raw.contests then
                local source = rec or ns.Custom.Read(raw)
                for _, blocked in ipairs(Gathering.ContestEntries(source)) do
                    if blocked.mapID and blocked.at >= a and blocked.at < b then
                        e.gatheringContests[#e.gatheringContests + 1] = blocked
                    end
                end
            end
        end
        local mapLead = Gathering.Lead(e.gathering, links)
        local lead = Gathering.Lead(e.gathering, links, Gathering.StoryScore)
        e.gatheringStory = lead
        local link = lead and links[lead]
        if link then
            e.gatheringLink, e.gatheringCloseCall, e.gatheringAid = link, link.call, link.aid
        end
        local marked, visits = {}, {}
        for _, event in ipairs(e.gatheringContests) do
            if not marked[event.node] then
                marked[event.node] = true
                visits[event.rec] = true
                e.gatheringLead[#e.gatheringLead + 1] = event
            end
        end
        if mapLead and (not visits[mapLead] or mapLead.outcome == "gathered" or Gathering.DangerScore(mapLead) > 0) then
            table.insert(e.gatheringLead, 1, mapLead)
        end
        for _, rec in ipairs(featured) do
            if rec ~= mapLead then e.gatheringLead[#e.gatheringLead + 1] = rec end
        end
    end,
    moment = function(j, rec, Own)
        if rec.node then
            local map, x, y = Own(j, rec.mapID, rec.x, rec.y, rec.at)
            return { kind = "gathering", t = rec.at, gather = rec.rec, contestNode = rec.node }, map, x, y
        end
        local map, x, y = Own(j, rec.mapID, rec.x, rec.y, rec.t)
        return { kind = "gathering", t = rec.t, gather = rec }, map, x, y
    end,
    searchTerms = function(rec, add)
        add(rec.subject)
        add(rec.subZone)
        add(rec.foe)
        local danger = Gathering.Encounter(rec)
        add(danger.attacker)
        add(danger.killer)
        add(Gathering.Title(rec))
        for _, item in ipairs(rec.yield or {}) do add(Gathering.ItemName(item)) end
    end,
})
