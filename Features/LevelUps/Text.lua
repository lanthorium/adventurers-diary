-- Dated and Together Diary milestones. A later sighting can update the ledger, but
-- the shared prose needs a witnessed rise while in the same party.
local _, ns = ...
local Text = ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Story, Format = ns.UI.StoryText, ns.UI.Format
local Journey = ns.Journey
local DUNGEON_STOP_WINDOW = 90

-- The first outdoor stop must follow the dungeon within one route reading.
local function DungeonBeforeLevel(journey, pin)
    local stop, dungeon = Journey.AdjacentAt(journey, pin.at)
    if not (stop and stop.kind == "stop" and pin.mapID and stop.mapID == pin.mapID and stop.subZone == pin.subZone
        and pin.at - stop.from <= DUNGEON_STOP_WINDOW and dungeon and dungeon.kind == "dungeon" and not dungeon.open
        and type(dungeon.name) == "string" and dungeon.name ~= "" and dungeon.to < pin.at
        and dungeon.to <= stop.from and stop.from - dungeon.to <= Journey.T.roadSampleGap
        and ns.DayStart(dungeon.to) == ns.DayStart(pin.at)) then return end
    return dungeon
end

Text.RegisterLines("level-milestone", { at = 31, lines = function() end,
    episodes = function(entry, journey, add)
        if entry.kind ~= "day" or not journey then return end
        local reached = {}
        for level, pin in pairs(journey.levels or {}) do
            if type(level) == "number" and type(pin.at) == "number" and pin.at >= entry.from and pin.at < entry.to then
                reached[#reached + 1] = level
            end
        end
        table.sort(reached)
        for _, level in ipairs(reached) do
            local pin = journey.levels[level]
            local place = pin.subZone and pin.subZone ~= "" and Text.Narrative.Place(pin)
            local line = place and Fmt(L["I reached level %1$d %2$s.##zone"], level, place)
                or Fmt(L["I reached level %d."], level)
            local fields = { "at", "$level" }
            if pin.mapID then fields[#fields + 1], fields[#fields + 2] = "mapID", "subZone" end
            local sources = { { record = pin, fields = fields } }
            local dungeon = place and DungeonBeforeLevel(journey, pin)
            if dungeon then
                local name = Text.Written(dungeon.name)
                if dungeon.name == pin.subZone then
                    line = Fmt(L["I reached level %1$d once I was outside %2$s."], level, name)
                else
                    line = Fmt(L["After leaving %1$s, I reached level %2$d %3$s.##zone"], name, level, place)
                end
                sources[#sources + 1] = { record = dungeon, fields = { "kind", "to", "name" } }
            end
            add(Text.Story({ at = pin.at, id = "level-milestone:" .. level, title = Fmt(L["Level %d"], level),
                text = line, priority = 55, automatic = false, outingMilestone = true, records = { pin },
                levelMilestone = place and { pin = pin, level = level, place = place, words = Fmt(L["I reached level %d."], level),
                    later = Fmt(L["A little later, I reached level %d."], level) },
                claims = { Text.Narrative.Claim("character.leveled", "recorded-level-milestone", pin.at, line,
                    sources, { level = level, map = pin.mapID,
                        subzone = place and pin.subZone or nil }) } }))
        end
    end })

local function GroupedAt(guid, session, at)
    local rows = ns.Interactions.For(guid) or {}
    local latest
    for _, row in ipairs(rows) do
        if row.me == session.me and type(row.time) == "number" and row.time <= at
            and (row.type == "group_join" or row.type == "group_leave")
            and (not latest or row.time > latest.time or (row.time == latest.time and row.type == "group_leave")) then
            latest = row
        end
    end
    if not latest or latest.type ~= "group_join" then return false end
    if latest.session then return latest.session == session.id end
    return ns.Sessions.BufferedJoins(guid, ns.Sessions.For(guid), rows)[latest] == session.id
end

local bySession, seenVersion, dataVersion = {}
local function PartyLevels(session)
    if seenVersion ~= ns.seenVersion or dataVersion ~= ns.dataVersion then
        bySession, seenVersion, dataVersion = {}, ns.seenVersion, ns.dataVersion
        for guid, rows in pairs(ns.history.interactions) do
            for _, row in ipairs(rows) do
                local c = row.context
                if row.type == "level_up" and c and c.partyLevel == true and type(row.session) == "number"
                    and type(c.level) == "number" and type(row.time) == "number" then
                    local list = ns.ListFor(bySession, row.session)
                    list[#list + 1] = { guid = guid, level = c.level, t = row.time, source = row }
                end
            end
        end
    end
    return bySession[session.id] or {}
end

local function OwnLevel(fact, name)
    local where = Story.Place(fact.source)
    if fact.grouped then
        return where and Fmt(L["I reached level %1$d %3$s while %2$s and I were grouped.##zone"], fact.object, name, where)
            or Fmt(L["I reached level %1$d while %2$s and I were grouped."], fact.object, name)
    end
    return where and Fmt(L["I reached level %1$d %3$s with %2$s nearby.##zone"], fact.object, name, where)
        or Fmt(L["I reached level %1$d with %2$s nearby."], fact.object, name)
end

local function RecollectOwnLevel(fact)
    local words = L["I reached level %1$d %2$s with them nearby.##zone"]
    local where = Story.Place(fact.source, words == "I reached level %1$d %2$s with them nearby.")
    return where and Fmt(words, fact.object, where)
        or Fmt(L["I reached level %d with them nearby."], fact.object)
end

local function LevelGroups(events, owner)
    local groups, byLevel, mine = {}, {}, nil
    for _, event in ipairs(events) do
        if event.guid == owner then
            mine = event
        else
            local name = Story.Name(event.guid)
            if name then
                local group = byLevel[event.level]
                if not group then
                    group = { level = event.level, names = {} }
                    groups[#groups + 1], byLevel[event.level] = group, group
                end
                group.names[#group.names + 1] = name
            end
        end
    end
    for _, group in ipairs(groups) do table.sort(group.names) end
    return mine, groups
end

local function PartyLevel(fact, name, owner)
    local mine, groups = LevelGroups(fact.events, owner)
    local where = Story.Place(mine and mine.source or fact.source)
    if #groups == 0 then return mine and OwnLevel(fact, name) end
    if mine and #groups == 1 and groups[1].level == mine.level then
        local names = groups[1].names
        names[#names + 1] = L["I##subject of a level-up"]
        local together = Format.List(names)
        return where and Fmt(L["%1$s reached level %2$d together %3$s.##zone"], together, mine.level, where)
            or Fmt(L["%1$s reached level %2$d together."], together, mine.level)
    end
    if not mine and #groups == 1 then
        local group = groups[1]
        local peers = Format.List(group.names)
        return where and ns.Plural(#group.names,
            L["%1$s reached level %2$d %3$s.|%1$s reached level %2$d together %3$s.##zone##plural"], peers, group.level, where)
            or ns.Plural(#group.names,
            L["%1$s reached level %2$d.|%1$s reached level %2$d together.##plural"], peers, group.level)
    end
    local clauses = {}
    local clause = mine and L["%1$s reached level %2$d|%1$s reached level %2$d##level clause after as##plural"]
        or L["%1$s reached level %2$d|%1$s reached level %2$d##level clause##plural"]
    for i, group in ipairs(groups) do
        clauses[i] = ns.Plural(#group.names, clause, Format.List(group.names), group.level)
    end
    local others = Format.List(clauses)
    if mine then
        return where and Fmt(L["I reached level %1$d %2$s as %3$s.##zone"], mine.level, where, others)
            or Fmt(L["I reached level %1$d as %2$s."], mine.level, others)
    end
    return where and Fmt(L["%1$s at about the same time %2$s.##zone"], others, where)
        or Fmt(L["%s at about the same time."], others)
end

local function Known(value)
    return value ~= nil and value ~= ""
end

local function SamePlace(a, b)
    local aSub = a.subZone or (a.context and a.context.subZone)
    local bSub = b.subZone or (b.context and b.context.subZone)
    return a.instanceID == b.instanceID and a.mapID == b.mapID
        and (not Known(a.zone) or not Known(b.zone) or a.zone == b.zone)
        and (not Known(aSub) or not Known(bSub) or aSub == bSub)
end

local function SameMilestone(rises, event)
    for _, rise in ipairs(rises) do
        if not SamePlace(rise.source, event.source) then return false end
    end
    return true
end

local function SharedLevels(item, guid, owner, add, suppliedLevels)
    local session = item.session or item.replacing
    if not session then return end
    local visit = item.visit
    local function Belongs(at)
        return type(at) == "number" and (not visit or (at >= visit.startedAt and at <= (visit.endedAt or ns.Now())))
    end
    local events = {}
    for _, milestone in ipairs(ns.Sessions.LevelMilestones(session, guid)) do
        if Belongs(milestone.t) and milestone.participants[guid] == "nearby" and type(milestone.level) == "number" then
            if GroupedAt(guid, session, milestone.t) then
                events[#events + 1] = { guid = owner, t = milestone.t, level = milestone.level, source = milestone }
            else
                add({ kind = "level", at = milestone.t, object = milestone.level, source = milestone,
                    priority = 80, words = OwnLevel, recollectionWords = RecollectOwnLevel })
            end
        end
    end
    if session.source == "group" then
        for _, event in ipairs(suppliedLevels or PartyLevels(session)) do
            if event.source.me == owner and Belongs(event.t) then events[#events + 1] = event end
        end
    end
    table.sort(events, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a.guid ~= b.guid then return a.guid < b.guid end
        return a.level < b.level
    end)

    local previous, repeated = {}, {}
    for _, event in ipairs(events) do
        local prior = previous[event.guid]
        if prior and prior.t == event.t then repeated[prior], repeated[event] = true, true end
        previous[event.guid] = event
    end

    local function AddMilestone(rises, actors)
        if not rises or not (actors[owner] or actors[guid]) then return end
        local lead = actors[owner] or actors[guid]
        local title
        if not actors[owner] then
            for _, event in ipairs(rises) do
                if event.level ~= lead.level then title = L["Level-ups"]; break end
            end
        end
        local own = #rises == 1 and actors[owner]
        add({ kind = "level", source = lead.source, at = rises[1].t, object = lead.level, title = title,
            grouped = true, priority = #rises > 1 and 81 or actors[owner] and 80 or 79, events = rises,
            words = own and OwnLevel or PartyLevel, recollectionWords = own and RecollectOwnLevel })
    end
    local rises, actors
    for _, event in ipairs(events) do
        -- Server timestamps are whole seconds. Anchor to the first rise so
        -- consecutive levels cannot keep extending a single milestone. If
        -- one actor rises twice in a second, neither rise can be paired reliably.
        if repeated[event] then
            AddMilestone({ event }, { [event.guid] = event })
        else
            if not rises or event.t > rises[1].t + 1 or actors[event.guid] or not SameMilestone(rises, event) then
                AddMilestone(rises, actors)
                rises, actors = {}, {}
            end
            rises[#rises + 1], actors[event.guid] = event, event
        end
    end
    AddMilestone(rises, actors)
end

ns.SharedStories.Register(function(item, guid, owner, add)
    SharedLevels(item, guid, owner, add)
    if not item.recollectionSessions then return end
    -- Only the hovered player's rows can contribute to this tooltip. The
    -- journal's all-person index would also pick up other party members.
    local bySession = {}
    for _, row in ipairs(item.recollectionRows) do
        local c = row.context
        if row.me == owner and row.type == "level_up" and c and c.partyLevel == true
            and type(row.session) == "number" and type(c.level) == "number" and type(row.time) == "number" then
            local events = ns.ListFor(bySession, row.session)
            events[#events + 1] = { guid = guid, level = c.level, t = row.time, source = row }
        end
    end
    for _, session in ipairs(item.recollectionSessions) do
        local events = bySession[session.id]
        if events or session.levelUps then
            SharedLevels({ session = session }, guid, owner, add, events or {})
        end
    end
end)
