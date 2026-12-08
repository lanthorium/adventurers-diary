-- The diary's long-history wording. Features can register their own
-- dated threads or supply a composition made from compatible threads.
local _, ns = ...
local L, Fmt = ns.L, ns.Fmt
local Story = ns.UI.RelationshipStory
local In, Across = Story.In, Story.Across

local function PlacedWords(L)
    return {
        groupedWeeks = L["We’ve kept grouping up over the weeks. I remember their company %s.##zone"],
        groupedMonths = L["We’ve kept grouping up over the months. I remember their company %s.##zone"],
        familiarQuests = L["I remember their company during my quests %s.##zone"],
        sharedQuests = L["We’ve worked on quests together %s more than once.##zone"],
        instanceWeeks = L["We’ve been together for boss fights over the weeks, including %s.##zone"],
        instanceMonths = L["We’ve been together for boss fights over the months, including %s.##zone"],
        teammatesWeeks = L["We’ve played on the same side over the weeks, including %s.##zone"],
        teammatesMonths = L["We’ve played on the same side over the months, including %s.##zone"],
        opponentsWeeks = L["We’ve played on opposing sides over the weeks, including %s.##zone"],
        opponentsMonths = L["We’ve played on opposing sides over the months, including %s.##zone"],
        tradeWeeks = L["We’ve kept trading over the weeks, including %s.##zone"],
        tradeMonths = L["We’ve kept trading over the months, including %s.##zone"],
        duelWeeks = L["We’ve kept meeting for duels over the weeks, including %s.##zone"],
        duelMonths = L["We’ve kept meeting for duels over the months, including %s.##zone"],
    }
end

local P = Story.PlaceWords(PlacedWords)

local function Months(thread)
    return thread.span >= 60 * ns.DAY
end

local function AnArea(words, plain, name, mapID)
    return name and name ~= "" and Fmt(words.text, In(words, mapID, name)) or plain
end

local function QuestPlaces(places)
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

local COMPANY = { "company" }
Story.RegisterThread("quest", { pools = COMPANY, adventure = true,
    history = function(profile) return { days = profile.questDays } end,
    role = function(_, profile) if profile.questing then return L["questing buddy##relationship"] end end,
})
Story.RegisterThread("group", { history = function(profile) return { days = profile.groupDays } end })
Story.RegisterThread("aid", { pools = COMPANY, adventure = true,
    role = function(history)
        if ns.CountKeys(history.days) >= 3 then return L["combat companion##relationship"] end
    end,
})
Story.RegisterThread("campfire", { pools = COMPANY })

local function SharedQuestPattern(evidence, offer)
    local map, best
    for id, place in pairs(evidence.questPlaces) do
        if place.last.zone and (not best or place.at > best.at or (place.at == best.at and id < map)) then
            map, best = id, place
        end
    end
    local words = P.sharedQuests
    local line = best and Fmt(words.text, In(words, map, best.last.zone))
        or L["We’ve worked on quests together more than once."]
    offer(line, "quest", 10, evidence.quest.at)
end

local function CompanyPattern(profile, threads, company, offer)
    local grouped = threads.group and threads.group.span and threads.group
    local first, second = QuestPlaces(profile.questPlaces)
    if first then
        local words = not grouped and P.familiarQuests or Months(grouped) and P.groupedMonths or P.groupedWeeks
        local where = second and Across(words, first.zone, second.zone) or In(words, first.place.mapID, first.zone)
        offer(Fmt(words.text, where), "quest", 10, company.last)
    elseif grouped then
        local words = Months(grouped) and L["We’ve kept grouping up over the months."]
            or L["We’ve kept grouping up over the weeks."]
        offer(words, "company", 10, grouped.last)
    elseif not company.hasAnchor then
        offer(Months(company) and L["I’ve had their company on outings across the months."]
            or L["I’ve had their company on outings across the weeks."], "company", 8, company.last)
    end
end

Story.RegisterPattern(function(profile, threads, pools, offer, evidence)
    local company = pools.company
    if evidence.quest then
        SharedQuestPattern(evidence, offer)
    elseif company and company.span then
        CompanyPattern(profile, threads, company, offer)
    end

    local aid, fire = evidence.aid, evidence.campfire
    if aid and fire then
        offer(L["They’ve come to my aid in fights. I’ve rested by the fire with them nearby more than once."],
            "aid", 9, math.max(aid.at, fire.at), nil, "campfire")
    elseif aid then
        offer(L["They’ve come to my aid in more than one fight."], "aid", 9, aid.at)
    elseif fire then
        offer(L["I’ve rested by the fire with them nearby more than once."], "campfire", 8, fire.at)
    end
    local trade = threads.trade
    if company and company.span and trade and trade.count >= 3 and not trade.span then
        offer(L["We’ve traded on several days."], "trade", 7, trade.last)
    end
end)

local function InstanceThread(family, key, label)
    Story.RegisterThread(family, { pools = COMPANY, anchor = true, adventure = true,
        history = function(profile) return profile[key] end,
        role = function(history) if history.shared >= 2 then return label end end,
        write = function(thread, offer)
            local visit = thread.history.latestShared
            local months = Months(thread)
            local words = months and P.instanceMonths or P.instanceWeeks
            local name = visit.name
            local where = name and name ~= "" and (words.english and In(words, nil, name)
                or ns.DungeonIn(visit.instanceID, name))
            local plain = months and L["We’ve been together for boss fights over the months."]
                or L["We’ve been together for boss fights over the weeks."]
            offer(where and Fmt(words.text, where) or plain, family, 8, visit.endedAt, thread.count)
        end })
end
InstanceThread("dungeon", "dungeons", L["dungeon companion##relationship"])
InstanceThread("raid", "raids", L["raid companion##relationship"])

local function MatchThread(side, pools, teammates)
    Story.RegisterThread(side, { pools = pools, anchor = teammates,
        history = function(profile)
            local matches = Story.MatchHistory(profile)
            return matches and matches[side]
        end,
        role = function(history)
            if teammates and history.count >= 2 then return L["battleground teammate##relationship"] end
            if not teammates and ns.CountKeys(history.days) >= 2 then return L["battleground opponent##relationship"] end
        end,
        write = function(thread, offer)
            local months = Months(thread)
            local words = teammates and (months and P.teammatesMonths or P.teammatesWeeks)
                or (months and P.opponentsMonths or P.opponentsWeeks)
            local plain
            if teammates then
                plain = months and L["We’ve played on the same side over the months."]
                    or L["We’ve played on the same side over the weeks."]
            else
                plain = months and L["We’ve played on opposing sides over the months."]
                    or L["We’ve played on opposing sides over the weeks."]
            end
            local match = thread.history.latest
            offer(AnArea(words, plain, match.mapName), "battleground", 8, match.endedAt, thread.count)
        end })
end
MatchThread("with", COMPANY, true)
MatchThread("against", nil, false)
Story.RegisterThread("travel", { pools = COMPANY, adventure = true,
    role = function(history) if history.count >= 2 then return L["travel companion##relationship"] end end,
})

local function FrequentPlace(history)
    local name, best, most
    for zone, place in pairs(history.places or {}) do
        local days = ns.CountKeys(place.days)
        if not best or days > most or (days == most and zone < name) then name, best, most = zone, place, days end
    end
    if best and most >= 2 then return name, best.mapID end
end

Story.RegisterThread("duel", {
    role = function(history) if history.count >= 2 then return L["duelling partner##relationship"] end end,
    write = function(thread, offer)
        local months = Months(thread)
        local name, mapID = FrequentPlace(thread.history)
        local words = months and P.duelMonths or P.duelWeeks
        local plain = months and L["We’ve kept meeting for duels over the months."]
            or L["We’ve kept meeting for duels over the weeks."]
        offer(AnArea(words, plain, name, mapID), "duel", 8, thread.last, thread.count)
    end,
})

Story.RegisterThread("trade", {
    role = function(history)
        if ns.CountKeys(history.days) >= 2 then return L["trading partner##relationship"] end
    end,
    write = function(thread, offer)
        local months = Months(thread)
        local name, mapID = FrequentPlace(thread.history)
        local words = months and P.tradeMonths or P.tradeWeeks
        local plain = months and L["We’ve kept trading over the months."] or L["We’ve kept trading over the weeks."]
        offer(AnArea(words, plain, name, mapID), "trade", 8, thread.last, thread.count)
    end,
})
