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
        groupedWeeks = L["We’ve kept grouping up over the weeks. I remember their company %s.##zone"],
        groupedMonths = L["We’ve kept grouping up over the months. I remember their company %s.##zone"],
        familiarQuests = L["They were often nearby for my quests %s.##zone##familiar companion"],
        instanceWeeks = L["We’ve been together for boss fights over the weeks, including %s.##zone"],
        instanceMonths = L["We’ve been together for boss fights over the months, including %s.##zone"],
        teammatesWeeks = L["We’ve played on the same side over the weeks, including %s.##zone"],
        teammatesMonths = L["We’ve played on the same side over the months, including %s.##zone"],
        trade = L["I remember them from our trades %s.##zone"],
        tradePlaces = L["We’ve traded %s.##zone##across zones"],
        duel = L["I remember our duels %s.##zone"],
        duelWins = L["We’ve both won duels %s.##zone"],
        visitReturn = L["We’ve been back %s together.##zone"],
        mixedSides = L["We were teammates %1$s and on opposite sides %2$s.##zone"],
        bothSides = L["We’ve been teammates and opponents %s.##zone"],
        teammates = L["We’ve played on the same side %s more than once.##zone"],
        opponents = L["We’ve met on opposing sides %s more than once.##zone"],
    }
end

-- A place follows the grammar of its sentence, including English fallback.
local P = PlacedWords(setmetatable({}, { __index = function(_, key)
    local text = L[key]
    return { text = text, english = text == ns.Locale.English(key) }
end }))
local ENGLISH_PAIR = ns.Locale.English("%1$s and %2$s")

local function In(words, mapID, zone)
    return ns.ZoneIn(mapID, zone, nil, words.english)
end

local function Across(words, first, second)
    if words.english then return ns.ZoneIn(nil, Fmt(ENGLISH_PAIR, first, second), nil, true) end
    return ns.ZonesIn({ first, second }, "in", Format.List)
end

local function RegularSpan(days)
    local ordered = {}
    for day in pairs(days) do ordered[#ordered + 1] = day end
    if #ordered < 5 then return end
    table.sort(ordered)
    -- Require repeated dates at both ends. One stray meeting far from a
    -- busy spell does not make the busy spell a long relationship.
    local span = ordered[#ordered - 1] - ordered[2]
    if span >= 7 * ns.DAY then
        return span, ordered[#ordered]
    end
end

local function Recurring(activity)
    return activity and ns.CountKeys(activity.days) >= 3
end

local function RecurringQuestPlaces(places)
    local recurring = {}
    for zone, place in pairs(places) do
        local days, quests = ns.CountKeys(place.days), ns.CountKeys(place.quests)
        if days >= 2 and quests >= 2 then
            recurring[#recurring + 1] = { zone = zone, place = place, days = days, quests = quests }
        end
    end
    table.sort(recurring, function(a, b)
        if a.days ~= b.days then return a.days > b.days end
        if a.quests ~= b.quests then return a.quests > b.quests end
        return a.zone < b.zone
    end)
    local first, second = recurring[1], recurring[2]
    if second and (first.place.first > second.place.first
        or (first.place.first == second.place.first and first.zone > second.zone)) then
        first, second = second, first
    end
    return first, second
end

local function EstablishedEncounters(profile, span, latest, offer)
    local teammates = profile.matches and profile.matches.with
    local teamSpan = teammates and RegularSpan(teammates.days)
    local raidSpan, dungeonSpan = RegularSpan(profile.raids.days), RegularSpan(profile.dungeons.days)
    local teamDays = teamSpan and ns.CountKeys(teammates.days) or 0
    local raidDays = raidSpan and ns.CountKeys(profile.raids.days) or 0
    local dungeonDays = dungeonSpan and ns.CountKeys(profile.dungeons.days) or 0
    if math.max(raidDays, dungeonDays) >= math.max(1, teamDays) then
        local family = raidDays > dungeonDays and "raid" or "dungeon"
        local months = (family == "raid" and raidSpan or dungeonSpan) >= 60 * ns.DAY
        local visit = (family == "raid" and profile.raids or profile.dungeons).latestShared
        local words = months and P.instanceMonths or P.instanceWeeks
        local name = visit.name
        local where = name and name ~= "" and (words.english and In(words, nil, name)
            or ns.DungeonIn(visit.instanceID, name))
        local plain = months and L["We’ve been together for boss fights over the months."]
            or L["We’ve been together for boss fights over the weeks."]
        offer(where and Fmt(words.text, where) or plain, family, 8, visit.endedAt)
    elseif teamSpan then
        local months = teamSpan >= 60 * ns.DAY
        local words = months and P.teammatesMonths or P.teammatesWeeks
        local name = teammates.latest.mapName
        local plain = months and L["We’ve played on the same side over the months."]
            or L["We’ve played on the same side over the weeks."]
        offer(name and name ~= "" and Fmt(words.text, In(words, nil, name)) or plain,
            "battleground", 8, teammates.latest.endedAt)
    else
        offer(span >= 60 * ns.DAY and L["I’ve had their company on outings across the months."]
            or L["I’ve had their company on outings across the weeks."], "company", 8, latest)
    end
end

local function EstablishedHistory(profile, offer)
    local active, activities = {}, profile.activities
    local function Include(days)
        for day in pairs(days) do active[day] = true end
    end
    Include(profile.questDays)
    Include(profile.dungeons.days)
    Include(profile.raids.days)
    if profile.matches and profile.matches.with then Include(profile.matches.with.days) end
    for _, family in ipairs({ "aid", "campfire", "travel" }) do
        local history = activities[family]
        if history then Include(history.days) end
    end
    local span, latest = RegularSpan(active)
    if not span then return end

    local grouped = RegularSpan(profile.groupDays)
    local first, second = RecurringQuestPlaces(profile.questPlaces)
    if first then
        local words = not grouped and P.familiarQuests or grouped >= 60 * ns.DAY and P.groupedMonths or P.groupedWeeks
        local where = second and Across(words, first.zone, second.zone) or In(words, first.place.mapID, first.zone)
        offer(Fmt(words.text, where), "quest", 10, latest)
    elseif grouped then
        local words = grouped >= 60 * ns.DAY and L["We’ve kept grouping up over the months."]
            or L["We’ve kept grouping up over the weeks."]
        offer(words, "company", 10, latest)
    else
        EstablishedEncounters(profile, span, latest, offer)
    end

    local aid, fire = Recurring(activities.aid), Recurring(activities.campfire)
    if aid and fire then
        offer(L["They’ve come to my aid in fights. I’ve often rested by the fire with them nearby."],
            "aid", 9, latest, nil, "campfire")
    elseif aid then
        offer(L["They’ve often come to my aid in fights."], "aid", 9, latest)
    elseif fire then
        offer(L["I’ve often rested by the fire with them nearby."], "campfire", 8, latest)
    end
    if Recurring(activities.trade) then
        offer(L["We’ve traded often, too."], "trade", 7, activities.trade.last)
    end
    return true
end

local function QuestScenes(guid, owner, profile, trades, offer)
    local outings = {}
    for zone, place in pairs(profile.questPlaces) do
        if place.last > place.first and ns.CountKeys(place.quests) >= 2 then
            outings[zone] = { mapID = place.mapID, last = place.last }
        end
    end

    local journey = ns.Characters.Get(guid) and ns.Journey.For(owner)
    local withoutPlace
    for _, record in ipairs(journey and ns.Journey.ChapterEvidence(journey) or {}) do
        if record.guid == guid and record.me == owner and record.kind == "invite" and record.directContact == "in" then
            offer(L["They invited me to their group."], "invite", 2, record.t)
        end
        if record.guid == guid and (not record.me or record.me == owner)
            and record.kind == "partyQuestObjectives" and record.joint and record.nearby
            and type(record.questID) == "number" and type(record.t) == "number" then
            local zone = ns.RowZone(record)
            if zone and zone ~= "" then
                local place = outings[zone] or { mapID = record.mapID, last = record.t }
                place.joint, place.last = true, math.max(place.last, record.t)
                outings[zone] = place
            else
                withoutPlace = math.max(withoutPlace or 0, record.t)
            end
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
    if travel and travel.count >= 2 and (not established or Recurring(travel)) then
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
    if duel and duel.count >= 2 and (not established or Recurring(duel)) then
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

local function MatchScenes(matches, offer)
    if not matches then return end
    local team, rival = matches.with and matches.with.latest, matches.against and matches.against.latest
    if team and rival and team.mapName and team.mapName ~= "" and rival.mapName and rival.mapName ~= ""
        and team.mapName ~= rival.mapName then
        local words = P.mixedSides
        offer(Fmt(words.text, In(words, nil, team.mapName), In(words, nil, rival.mapName)),
            "battleground", 6, math.max(team.endedAt, rival.endedAt))
    end
    local function Side(history, other, sameSide)
        if not history then return end
        for zone, place in pairs(history.places) do
            local opposite = other and other.places[zone]
            if opposite and sameSide then
                offer(Fmt(P.bothSides.text, In(P.bothSides, nil, zone)), "battleground", 6,
                    math.max(place.last, opposite.last))
            elseif place.count >= 2 then
                local words = sameSide and P.teammates or P.opponents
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
    Side(matches.with, matches.against, true)
    Side(matches.against, matches.with, false)
end

local function Recollections(guid, owner, profile, offer)
    local deeds = { all = {}, recollectionOwner = owner, recollectionSessions = profile.moments, recollectionRows = profile.rows }
    for _, row in ipairs(profile.rows) do
        if row.me == owner and type(row.time) == "number" then
            local kind = ns.Rows.Get(row.type)
            if row.type == "group_join" then
                offer(L["We grouped up."], "group", 1, row.time)
            elseif kind.directContact then
                offer(kind.directContact == "in" and L["They whispered to me."] or L["I whispered to them."],
                    "whisper", 1, row.time)
            else
                if not (kind.structural or kind.hidden or kind.chat or kind.observed) then
                    if not deeds.row then deeds.row = row
                    else deeds.all[#deeds.all + 1] = { row = row } end
                end
                if kind.activity == "trade" then
                    local place = StoryText.Place(row)
                    offer(place and Fmt(L["We traded %s.##zone"], place) or L["We traded."], "trade", place and 3 or 2, row.time)
                elseif kind.recollection then
                    local text, family = kind.recollection(row)
                    offer(text, family or (kind.relationship and kind.relationship(row)) or row.type, 3, row.time)
                end
            end
        end
    end
    StoryText.Recollections(deeds, guid, offer)

    for _, p in ipairs(profile.groupSessions) do
        local zone = p.zones and p.zones[#p.zones]
        if zone and zone ~= "" then
            offer(Fmt(L["I saw them %s.##zone"], ns.ZoneIn(nil, zone)), "group", 2, p.last, 1)
        end
    end
end

local function Stronger(a, b)
    if a.weight ~= b.weight then return a.weight > b.weight end
    if a.interest ~= b.interest then return a.interest > b.interest end
    if a.at ~= b.at then return a.at > b.at end
    if a.family ~= b.family then return a.family < b.family end
    if type(a.text) == "string" and type(b.text) == "string" then return a.text < b.text end
    if type(a.text) ~= type(b.text) then return type(a.text) == "string" end
    return a.order < b.order
end

function RelationshipStory.Lines(guid, owner, profile)
    local candidates = {}
    local function Offer(text, family, weight, at, interest, also)
        if not text or type(at) ~= "number" then return end
        local order = #candidates + 1
        candidates[order] = { text = text, family = family, also = also,
            weight = weight, at = at, interest = interest or 0, order = order }
    end
    local established = EstablishedHistory(profile, Offer)
    local trades = profile.activities.trade and profile.activities.trade.places or {}
    QuestScenes(guid, owner, profile, trades, Offer)
    TradeScenes(trades, Offer)
    OtherPatterns(profile.activities, established, Offer)
    InstanceScenes(profile.dungeons, false, Offer)
    InstanceScenes(profile.raids, true, Offer)
    MatchScenes(profile.matches, Offer)
    Recollections(guid, owner, profile, Offer)

    table.sort(candidates, Stronger)
    local lines, covered = {}, {}
    for _, candidate in ipairs(candidates) do
        if #lines == 2 or (#lines == 1 and candidate.weight < (established and 5 or 4)) then break end
        if not covered[candidate.family] and not (candidate.also and covered[candidate.also]) then
            local text = candidate.text
            if type(text) == "function" then text = text() end
            if text and text ~= "" then
                lines[#lines + 1] = text
                covered[candidate.family] = true
                if candidate.also then covered[candidate.also] = true end
            end
        end
    end
    return lines
end
