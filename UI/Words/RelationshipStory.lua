-- A tooltip recalls the places and activities that keep turning up in a
-- relationship. A linked scene can use several records; a rare, concrete
-- deed can still stand on its own.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Format, StoryText = ns.UI.Format, ns.UI.StoryText
local RelationshipStory = {}
ns.UI.RelationshipStory = RelationshipStory

local function PlacedWords(L)
    return {
        sharedQuest = L["We quested together %s.##zone"],
        nearbyQuest = L["I remember them from my quests %s.##zone"],
        sharedQuestAndTrade = L["We quested together %s. We traded there too.##zone"],
        nearbyQuestAndTrade = L["I remember them from my quests %s. We traded there too.##zone"],
        sharedQuestPlaces = L["We quested together %s.##zone##across zones"],
        nearbyQuestPlaces = L["I remember them from my quests %s.##zone##across zones"],
        trade = L["I remember them from our trades %s.##zone"],
        tradePlaces = L["We’ve traded %s.##zone##across zones"],
        duel = L["I remember our duels %s.##zone"],
        duelWins = L["We’ve both won duels %s.##zone"],
        visitReturn = L["We’ve been back %s together.##zone"],
        teammates = L["We’ve played on the same side %s more than once.##zone"],
        opponents = L["We’ve met on opposing sides %s more than once.##zone"],
        alliedFirstSamePlace = L["%s, we were on the same side in one match and on opposing sides in a later one.##zone"],
        opposedFirstSamePlace = L["%s, we were on opposing sides in one match and on the same side in a later one.##zone"],
        alliedFirstTwoPlaces = L["We were on the same side %1$s and on opposing sides in a later match %2$s.##zone"],
        opposedFirstTwoPlaces = L["We were on opposing sides %1$s and on the same side in a later match %2$s.##zone"],
    }
end

-- A place follows the grammar of its sentence, including English fallback.
function RelationshipStory.PlaceWords(build)
    return build(setmetatable({}, { __index = function(_, key)
        local text = L[key]
        return { text = text, english = text == ns.Locale.English(key) }
    end }))
end
local P = RelationshipStory.PlaceWords(PlacedWords)
local ENGLISH_PAIR = ns.Locale.English("%1$s and %2$s")

function RelationshipStory.In(words, mapID, zone)
    return ns.ZoneIn(mapID, zone, nil, words.english)
end

function RelationshipStory.Across(words, first, second)
    if words.english then return ns.ZoneIn(nil, Fmt(ENGLISH_PAIR, first, second), nil, true) end
    return ns.ZonesIn({ first, second }, "in", Format.List)
end
local In, Across = RelationshipStory.In, RelationshipStory.Across

local threads, patterns, registered = {}, {}, {}

-- A feature only needs to supply a dated history and its own wording. A
-- pool lets compatible threads support a wider account. Each writer still
-- needs its own span before it can date the activity it describes.
function RelationshipStory.RegisterThread(id, spec)
    assert(not registered[id], "duplicate relationship thread: " .. id)
    registered[id] = true
    threads[#threads + 1] = { id = id, spec = spec }
end

function RelationshipStory.RegisterPattern(writer)
    patterns[#patterns + 1] = writer
end

local function History(entry, profile)
    if entry.spec.history then return entry.spec.history(profile) end
    return profile.activities[entry.id]
end

function RelationshipStory.AddDetails(profile, add)
    for _, entry in ipairs(threads) do
        local words = entry.spec.details
        if words then
            local history = History(entry, profile)
            local text = history and words(history)
            if text then add(text) end
        end
    end
end

local function Dated(days)
    local ordered = {}
    for day in pairs(days) do ordered[#ordered + 1] = day end
    table.sort(ordered)
    local n = #ordered
    local result = { count = n, last = ordered[n] }
    -- Two dates at either end keep an isolated early or late encounter from
    -- giving a busy spell a misleadingly long history.
    if n >= 5 then
        local span = ordered[n - 1] - ordered[2]
        if span >= 7 * ns.DAY then result.span = span end
    end
    return result, ordered
end

local ROLE_WINDOW = 42 * ns.DAY

local function LatestRecurringDay(ordered)
    for i = #ordered, 2, -1 do
        if ordered[i] - ordered[i - 1] < ROLE_WINDOW then return ordered[i] end
    end
end

local function DaysInWindow(days, latest)
    if not latest then return 0 end
    local recent = 0
    for day in pairs(days) do
        if day <= latest and day > latest - ROLE_WINDOW then recent = recent + 1 end
    end
    return recent
end

function RelationshipStory.Roles(profile)
    local roles = {}
    local latest
    for order, entry in ipairs(threads) do
        local spec = entry.spec
        local history = spec.role and History(entry, profile)
        local text = history and spec.role(history, profile)
        if text then
            local role, ordered = Dated(history.days)
            role.text, role.days, role.order, role.adventure = text, history.days, order, spec.adventure
            roles[#roles + 1] = role
            local day = LatestRecurringDay(ordered)
            if day and (not latest or day > latest) then latest = day end
        end
    end

    -- One fresh outing, even with an old record of the same kind, cannot
    -- advance the window or take over the heading.
    local sustained
    for _, role in ipairs(roles) do
        role.recent = DaysInWindow(role.days, latest)
        sustained = sustained or role.recent >= 3
    end

    local adventureDays, adventureKinds = {}, 0
    for _, role in ipairs(roles) do
        if role.adventure and role.count >= 2 and (not sustained or role.recent >= 2) then
            adventureKinds = adventureKinds + 1
            for day in pairs(role.days) do adventureDays[day] = true end
        end
    end

    local companion = adventureKinds >= 2 and Dated(adventureDays)
    if companion and companion.span then
        companion.text = companion.span >= 60 * ns.DAY and L["long-time adventuring companion##relationship"]
            or L["regular adventuring companion##relationship"]
        companion.recent, companion.order = DaysInWindow(adventureDays, latest), 0
        roles[#roles + 1] = companion
    else
        companion = nil
    end

    table.sort(roles, function(a, b)
        local aRecent, bRecent = math.max(1, a.recent), math.max(1, b.recent)
        if aRecent ~= bRecent then return aRecent > bRecent end
        if a.count ~= b.count then return a.count > b.count end
        return a.order < b.order
    end)

    local labels = {}
    for _, role in ipairs(roles) do
        if (not sustained or role.recent > 0) and not (companion and role.adventure) then
            labels[#labels + 1] = role.text
            if #labels == 3 then break end
        end
    end
    if #labels == 0 and profile.partyDays >= 3 then
        labels[1] = L["regular party companion##relationship"]
    end
    return labels
end

local function WritePatterns(profile, evidence, offer)
    local dates, pools = {}, {}
    for _, entry in ipairs(threads) do
        local id, spec = entry.id, entry.spec
        local history = History(entry, profile)
        if history and next(history.days) then
            local thread = Dated(history.days)
            thread.history = history
            dates[id] = thread
            for _, poolID in ipairs(spec.pools or {}) do
                local pool = pools[poolID] or { days = {} }
                for day in pairs(history.days) do pool.days[day] = true end
                pool.hasAnchor = pool.hasAnchor or (thread.span and spec.anchor and spec.write ~= nil)
                pools[poolID] = pool
            end
        end
    end
    for id, pool in pairs(pools) do
        local summary = Dated(pool.days)
        summary.hasAnchor = pool.hasAnchor
        pools[id] = summary
    end
    for _, writer in ipairs(patterns) do writer(profile, dates, pools, offer, evidence) end
    for _, entry in ipairs(threads) do
        local thread, write = dates[entry.id], entry.spec.write
        if thread and thread.span and write then write(thread, offer) end
    end
    return pools
end

local function QuestScenes(profile, evidence, trades, offer)
    local outings = {}
    for zone, place in pairs(profile.questPlaces) do
        if place.last > place.first and ns.CountKeys(place.quests) >= 2 then
            outings[zone] = { mapID = place.mapID, last = place.last }
        end
    end

    for _, record in ipairs(evidence.invites) do
        offer(L["They invited me to their group."], "invite", 2, record.t)
    end
    local withoutPlace
    for _, record in ipairs(evidence.quests) do
        local zone = ns.RowZone(record)
        if zone and zone ~= "" then
            local place = outings[zone] or { mapID = record.mapID, last = record.t }
            place.joint, place.last = true, math.max(place.last, record.t)
            outings[zone] = place
        else
            withoutPlace = math.max(withoutPlace or 0, record.t)
        end
    end

    local nearby, joint = {}, {}
    for zone, place in pairs(outings) do
        local trade = trades[zone]
        local words = place.joint and P.sharedQuest or P.nearbyQuest
        if trade then
            words = place.joint and P.sharedQuestAndTrade or P.nearbyQuestAndTrade
        end
        offer(Fmt(words.text, In(words, place.mapID, zone)), "quest", trade and 7 or place.joint and 6 or 5,
            trade and math.max(place.last, trade.last) or place.last, nil, trade and "trade")
        local list = place.joint and joint or nearby
        list[#list + 1] = { zone = zone, last = place.last }
    end
    local function AcrossZones(list, words, weight)
        if #list < 2 then return end
        table.sort(list, function(a, b)
            if a.last ~= b.last then return a.last > b.last end
            return a.zone < b.zone
        end)
        local first, second = list[2], list[1]
        offer(Fmt(words.text, Across(words, first.zone, second.zone)),
            "quest", weight, second.last)
    end
    AcrossZones(joint, P.sharedQuestPlaces, 7)
    AcrossZones(nearby, P.nearbyQuestPlaces, 6)
    if withoutPlace then offer(L["We worked on a quest together."], "quest", 4, withoutPlace) end
end

local function TradeScenes(places, offer)
    local first, second
    for zone, place in pairs(places) do
        if ns.DayStart(place.first) ~= ns.DayStart(place.last) then
            offer(Fmt(P.trade.text, In(P.trade, place.mapID, zone)),
                "trade", 5, place.last)
        end
        local entry = { zone = zone, last = place.last }
        if not first or entry.last > first.last or (entry.last == first.last and entry.zone < first.zone) then
            second, first = first, entry
        elseif not second or entry.last > second.last or (entry.last == second.last and entry.zone < second.zone) then
            second = entry
        end
    end
    if second then
        local where = Across(P.tradePlaces, second.zone, first.zone)
        offer(Fmt(P.tradePlaces.text, where), "trade", 5, first.last)
    end
end

local function OtherPatterns(activities, established, offer)
    local travel, duel = activities.travel, activities.duel
    if travel and travel.count >= 2 and (not established or ns.CountKeys(travel.days) >= 3) then
        local modes = travel.modes or {}
        local text = L["I’ve had them for company along the way."]
        local weight = 5
        if modes.boat and modes.flight then
            text = L["I’ve had them for company on a ferry and in the air."]
            weight = 6
        elseif modes.boat and modes.boat >= 2 then
            text = L["I’ve met them on more than one ferry crossing."]
        elseif modes.flight and modes.flight >= 2 then
            text = L["I’ve had them for company on more than one flight."]
        elseif modes.follow and modes.follow >= 2 then
            text = L["I’ve followed them for stretches of the road."]
        end
        offer(text, "travel", weight, travel.last)
    end
    if duel and duel.count >= 2 and (not established or ns.CountKeys(duel.days) >= 3) then
        for zone, place in pairs(duel.places or {}) do
            if place.count >= 2 then
                local words = place.won and place.lost and P.duelWins or P.duel
                offer(Fmt(words.text, In(words, place.mapID, zone)), "duel", 5, place.last, 1)
            end
        end
        offer(L["I know them from our duels."], "duel", 4, duel.last)
    end
end

local function InstanceScenes(history, raid, offer)
    local family = raid and "raid" or "dungeon"
    for _, place in pairs(history.places) do
        if place.count >= 2 then
            local visit = place.latest
            local to = P.visitReturn.english and ns.ZoneIn(nil, visit.name, "to", true)
                or ns.DungeonIn(visit.instanceID, visit.name, "to")
            offer(Fmt(P.visitReturn.text, to), family, 5, visit.endedAt)
        end
    end
    local shared, visit = history.latestShared, history.latest
    if shared then
        local place = shared.name and shared.name ~= "" and ns.DungeonIn(shared.instanceID, shared.name)
        local unnamed = raid and L["We were together for a raid boss fight."]
            or L["We were together for a boss fight in a dungeon."]
        offer(place and Fmt(L["We were together for a boss fight %s.##zone"], place) or unnamed,
            family, 4, shared.endedAt)
    elseif visit then
        local place = visit.name and visit.name ~= "" and ns.DungeonIn(visit.instanceID, visit.name)
        local unnamed = raid and L["We were grouped while I was in a raid."]
            or L["We were grouped while I was in a dungeon."]
        offer(place and Fmt(L["We were grouped while I was %s.##zone"], place) or unnamed,
            family, 2, visit.endedAt, 2)
    end
end

-- A mixed history cannot establish a single recurring battleground role.
function RelationshipStory.MatchHistory(profile)
    local matches = profile.matches
    if matches and not (matches.with and matches.against) then return matches end
end

local function MatchContrast(matches, offer)
    local allied, opposed = matches.with.latest, matches.against.latest
    local alliedFirst = allied.endedAt < opposed.endedAt
    local earlier, later = allied, opposed
    if not alliedFirst then earlier, later = opposed, allied end
    -- One owner cannot play overlapping matches. An ID or a tie-breaker
    -- alone cannot prove that two receipts describe successive games.
    if not ns.JourneyID(earlier.id) or not ns.JourneyID(later.id) or earlier.id == later.id
        or type(earlier.startedAt) ~= "number" or type(later.startedAt) ~= "number"
        or earlier.startedAt >= earlier.endedAt or earlier.endedAt > later.startedAt
        or later.startedAt >= later.endedAt then return end

    local first, second = earlier.mapName, later.mapName
    local text
    if first and first ~= "" and second and second ~= "" then
        if first == second then
            local words = alliedFirst and P.alliedFirstSamePlace or P.opposedFirstSamePlace
            text = ns.Locale.grammar.Capital(Fmt(words.text, In(words, nil, first)))
        else
            local words = alliedFirst and P.alliedFirstTwoPlaces or P.opposedFirstTwoPlaces
            text = Fmt(words.text, In(words, nil, first), In(words, nil, second))
        end
    else
        text = alliedFirst
            and L["We were on the same side in one battleground match and on opposing sides in a later one."]
            or L["We were on opposing sides in one battleground match and on the same side in a later one."]
    end
    offer(text, "battleground", 4, later.endedAt)
end

local function MatchScenes(profile, offer)
    local matches = profile.matches
    if matches and matches.with and matches.against then
        MatchContrast(matches, offer)
        return
    end
    local history = matches and (matches.with or matches.against)
    if not history then return end
    local sameSide = matches.with ~= nil
    local words = sameSide and P.teammates or P.opponents
    for zone, place in pairs(history.places) do
        if place.count >= 2 then
            offer(Fmt(words.text, In(words, nil, zone)), "battleground", 5, place.last)
        end
    end
    local match = history.latest
    local plain = sameSide and L["We were on the same side in a battleground."]
        or L["We were on opposing sides in a battleground."]
    local placed = sameSide and L["We were on the same side %s.##zone"]
        or L["We were on opposing sides %s.##zone"]
    local where = match.mapName and match.mapName ~= "" and ns.ZoneIn(nil, match.mapName)
    offer(where and Fmt(placed, where) or plain, "battleground", where and 4 or 3, match.endedAt)
end

local function Recollections(guid, owner, profile, offer)
    local function OfferRowFallback(row, kind)
        if row.type == "group_join" then
            offer(L["We grouped up."], "group", 1, row.time)
        elseif kind.directContact then
            offer(kind.directContact == "in" and L["They whispered to me."] or L["I whispered to them."],
                "whisper", 1, row.time)
        elseif kind.activity == "trade" then
            local place = StoryText.Place(row)
            offer(place and Fmt(L["We traded %s.##zone"], place) or L["We traded."], "trade", place and 3 or 2, row.time)
        elseif kind.recollection then
            local text, family = kind.recollection(row)
            offer(text, family or (kind.relationship and kind.relationship(row)) or row.type, 3, row.time)
        end
    end
    local deeds = ns.SharedStories.PersonRecollectionItem(owner, profile.rows, profile.moments, profile.visits,
        { onRow = OfferRowFallback, checkpoint = profile.checkpoint })
    StoryText.Recollections(deeds, guid, offer)

    for _, p in ipairs(profile.groupSessions) do
        local zone = p.zones and p.zones[#p.zones]
        if zone and zone ~= "" then
            offer(Fmt(L["I saw them %s.##zone"], ns.ZoneIn(nil, zone)), "group", 2, p.last, 1)
        end
    end
end

-- Pattern weights run on a shorter scale than evidence-backed moments.
local PATTERN_POINTS = 8

local function Stronger(a, b)
    if a.pattern ~= b.pattern then return a.pattern end
    if a.score ~= b.score then return a.score > b.score end
    if a.interest ~= b.interest then return a.interest > b.interest end
    if a.at ~= b.at then return a.at > b.at end
    if a.family ~= b.family then return a.family < b.family end
    if type(a.text) == "string" and type(b.text) == "string" then return a.text < b.text end
    if type(a.text) ~= type(b.text) then return type(a.text) == "string" end
    return a.order < b.order
end

function RelationshipStory.Lines(guid, owner, profile)
    local candidates, latest = {}, 0
    local function Offer(text, family, weight, at, interest, also, moment, example)
        if not text or type(at) ~= "number" then return end
        latest = math.max(latest, at)
        local order = #candidates + 1
        candidates[order] = { text = text, family = family, also = also,
            weight = weight, at = at, interest = interest or 0, moment = moment, example = example, order = order }
    end
    local evidence = ns.Relationships.RecallEvidence(guid, owner, profile)
    local pools = WritePatterns(profile, evidence, Offer)
    local patternCount = #candidates
    local established = pools.company and pools.company.span
    local trades = profile.activities.trade and profile.activities.trade.places or {}
    QuestScenes(profile, evidence, trades, Offer)
    TradeScenes(trades, Offer)
    OtherPatterns(profile.activities, established, Offer)
    InstanceScenes(profile.dungeons, false, Offer)
    InstanceScenes(profile.raids, true, Offer)
    MatchScenes(profile, Offer)
    Recollections(guid, owner, profile, Offer)

    -- Let supported patterns describe the relationship. Individual memories
    -- can fill either line when there is too little history for a pattern.
    for index, candidate in ipairs(candidates) do
        candidate.pattern = index <= patternCount and candidate.weight >= 4
        candidate.score = candidate.weight * PATTERN_POINTS
        if candidate.moment then
            -- Recent memories gain up to 18 points compared to past outings.
            -- Strong older moments can still win, and time away changes nothing.
            local age = (latest - candidate.at) / ns.DAY
            local freshness = math.max(0, 18 - 2 * age)
            candidate.score = math.max(candidate.score, candidate.moment + freshness)
        end
    end
    table.sort(candidates, Stronger)

    -- A provider can mark a proved consequence as an example of its own
    -- pattern. The example inherits that pattern's slot.
    local examples = {}
    for _, candidate in ipairs(candidates) do
        if candidate.example and not examples[candidate.family] then
            examples[candidate.family] = candidate
        end
    end

    local lines, covered = {}, {}
    local function Take(candidate)
        if covered[candidate.family] or (candidate.also and covered[candidate.also]) then return end
        local text = candidate.text
        if type(text) == "function" then text = text() end
        if not text or text == "" then return end
        lines[#lines + 1] = text
        covered[candidate.family] = true
        if candidate.also then covered[candidate.also] = true end
        return true
    end

    for _, candidate in ipairs(candidates) do
        if #lines == 2 or (#lines == 1 and candidate.score < 4 * PATTERN_POINTS) then break end
        local example = candidate.pattern and examples[candidate.family]
        if not (example and Take(example)) then Take(candidate) end
    end
    return lines
end
