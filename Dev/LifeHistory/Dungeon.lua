-- Development adapter for instance visits. Every retained occurrence can be
-- read through the visit's document. The adapter does not rewrite the visit.
local _, ns = ...
local History, L, Fmt = ns.LifeHistory, ns.L, ns.Fmt
local Written, List = ns.UI.JourneyText.Written, ns.UI.Format.List

local function Text(value)
    value = ns.Plain(value)
    if type(value) ~= "string" then return end
    local text = Written(value)
    if text ~= "" then return text end
end

local function Time(value)
    value = ns.Plain(value)
    if type(value) == "number" and value >= 0 and value < math.huge then return value end
end

local function ID(value) return ns.JourneyID(ns.Plain(value)) end

History.RegisterKind("dungeon-enter", function(fact)
    local d = fact.data
    if not d.name then return L["I entered a dungeon."] end
    return Fmt(L["I went %s.##zone"], ns.DungeonIn(d.instanceID, d.name, "into"))
end)

History.RegisterKind("dungeon-company", function(fact)
    local d = fact.data
    if d.atEntry then return Fmt(L["The group at the start included %s."], List(d.names)) end
    return Fmt(L["The group included %s somewhere along the way."], List(d.names))
end)

History.RegisterKind("dungeon-member", function(fact)
    local d = fact.data
    if d.left then return Fmt(L["%s was no longer in the group."], d.name) end
    return Fmt(L["%s was in the group by this point."], d.name)
end)

local ATTEMPTS = {
    failure = { L["The attempt on %s ended without success."], L["An attempt ended without success."] },
    success = { L["The encounter with %s ended in victory."], L["An encounter ended in victory."] },
    unknown = { L["The diary has no result for the attempt on %s."], L["The diary has no result for an attempt."] },
    open = { L["The attempt on %s had no observed ending."], L["An attempt had no observed ending."] },
}

History.RegisterKind("dungeon-attempt", function(fact)
    local d = fact.data
    if d.name and d.earlierFailure then
        if d.outcome == "failure" then return Fmt(L["A later attempt on %s also ended without success."], d.name) end
        if d.outcome == "success" then return Fmt(L["A later attempt on %s ended in victory."], d.name) end
    end
    local wording = ATTEMPTS[d.outcome]
    return d.name and Fmt(wording[1], d.name) or wording[2]
end)

History.RegisterKind("dungeon-death", function(fact)
    local d = fact.data
    if d.own then
        return d.killer and Fmt(L["I died to %s."], d.killer) or L["I died."]
    end
    if d.name and d.killer then return Fmt(L["%1$s died to %2$s."], d.name, d.killer) end
    return d.name and Fmt(L["%s died."], d.name) or L["Someone in the group died."]
end)

History.RegisterKind("dungeon-item", function(fact)
    local d = fact.data
    if d.roll then
        if d.own then return Fmt(L["I won the roll for %s."], d.item) end
        return d.name and Fmt(L["%1$s won the roll for %2$s."], d.name, d.item)
            or Fmt(L["Someone in the group won the roll for %s."], d.item)
    end
    if d.own then return Fmt(L["I received %s."], d.item) end
    return d.name and Fmt(L["%1$s received %2$s."], d.name, d.item)
        or Fmt(L["Someone in the group received %s."], d.item)
end)

History.RegisterKind("dungeon-victory", function(fact)
    local d = fact.data
    if d.loot then return Fmt(L["Loot was the only clue to a victory over %s."], d.name) end
    return Fmt(L["The diary has a victory over %s without a time for the attempt."], d.name)
end)

History.RegisterKind("dungeon-passage", function(fact)
    local d = fact.data
    if d.returned then return L["I went back inside."] end
    if d.outside then return L["I went outside."] end
    if d.open then return L["The visit remains open in the diary."] end
    return L["The diary’s account of the visit ends here."]
end)

local COVERAGE_PARTS = {
    attempts = L["encounter attempts"],
    deaths = L["individual deaths"],
    loot = L["items received"],
    rolls = L["loot rolls"],
    spans = L["comings and goings"],
}

History.RegisterKind("dungeon-coverage", function(fact)
    local names = {}
    for i, part in ipairs(fact.data.parts) do names[i] = COVERAGE_PARTS[part] end
    return Fmt(L["Parts of this visit may be missing, including %s."], List(names))
end)

local function Coverage(visit)
    local missing = {}
    -- Capture caps in Core/Instances.lua. A full retained list is evidence
    -- of possible omissions. A larger death tally establishes a detail gap.
    if #(visit.pulls or {}) >= 60 then missing[#missing + 1] = "attempts" end
    local deaths = #(visit.deathLog or {})
    if deaths >= 60 or (Time(visit.deaths) or 0) > deaths then missing[#missing + 1] = "deaths" end
    if #(visit.loot or {}) >= 40 then missing[#missing + 1] = "loot" end
    if #(visit.rolls or {}) >= 40 then missing[#missing + 1] = "rolls" end
    if #(visit.spans or {}) >= 40 then missing[#missing + 1] = "spans" end
    return missing
end

-- Death and loot arrays can be compacted by forgetting a person. Count
-- occurrences within that person's own timestamp so other anchors stay put.
local function RowID(list, guid, at)
    local key = guid .. ":" .. string.format("%.17g", at)
    local occurrence = (list[key] or 0) + 1
    list[key] = occurrence
    return key .. ":" .. occurrence
end

local function Name(guid, member)
    local first, surname = member and ns.Plain(member.first), member and ns.Plain(member.surname)
    if type(first) == "string" and first ~= "" then
        local name = Text(ns.JoinName(first, type(surname) == "string" and surname or nil))
        if name then return name end
    end
    return Text(ns.Characters.FullName(guid))
end

local function Visit(owner, visit, emit)
    local visitID, start = ID(visit.id), Time(visit.startedAt)
    if not visitID or not start then return end
    local key = "run:" .. string.format("%.0f", visitID)
    local title = Text(visit.name) or L["A dungeon"]
    local instanceID = ID(visit.instanceID)
    local floor = instanceID and ns.Dungeons.MainFloor(visit, visit.wing)
    local mapID = floor and ID(floor.uiMapID)
    local places = mapID and { [mapID] = title } or nil
    -- A temporary exit writes endedAt, then Enter reuses the same visit.
    -- The open marker, rather than a former exit, bounds what is visible.
    local open = ns.db.meta.openVisit == visitID
    local stopped = not open and Time(visit.endedAt) or nil
    local last = start
    local function Add(slot, at, kind, scene, heading, data, people, items, sequence)
        if not at or at < start or (stopped and at > stopped) then return end
        last = math.max(last, at)
        local id = key .. ":" .. slot
        emit({ id = id, source = id, owner = owner, kind = "dungeon-" .. kind,
            experience = key, title = title, scene = scene, heading = heading, at = at,
            sequence = sequence, people = people, places = places, items = items, data = data })
        return id
    end

    local place = Text(visit.name)
    Add("enter", start, "enter", "arrival", L["Arrival"],
        { name = place, instanceID = instanceID }, nil, nil, 0)
    local members, named = {}, {}
    local entry, undated, initial, later = {}, {}, {}, {}
    for rosterIndex, member in ipairs(visit.members or {}) do
        local guid = ns.SafeGUID(member.guid)
        if guid and guid ~= owner and not members[guid] then
            local name = Name(guid, member)
            members[guid], named[guid] = member, name
            if name then
                local joined, left = Time(member.joined), Time(member.left)
                if joined == start then
                    entry[#entry + 1], initial[guid] = name, name
                elseif joined and joined > start then
                    Add("member:" .. guid .. ":observed", joined, "member", "company", L["The group"],
                        { name = name }, { [guid] = name }, nil, rosterIndex * 2)
                else
                    undated[#undated + 1], later[guid] = name, name
                end
                if left and (not joined or left >= joined) then
                    Add("member:" .. guid .. ":left", left, "member", "company", L["The group"],
                        { name = name, left = true }, { [guid] = name }, nil, rosterIndex * 2 + 1)
                end
            end
        end
    end
    if #entry > 0 then
        Add("company:initial", start, "company", "arrival", L["Arrival"], { names = entry, atEntry = true }, initial, nil, 1)
    end
    if #undated > 0 then
        Add("company:undated", start, "company", "arrival", L["Arrival"], { names = undated }, later, nil, 2)
    end

    local scenes, victories, failures = {}, {}, {}
    for i, pull in ipairs(visit.pulls or {}) do
        local observedStart, stop = Time(pull.start), Time(pull.stop)
        local readable = ns.Plain(pull.secret) ~= true
        local name = readable and Text(pull.name)
        local encounter = readable and ID(pull.id)
        local outcome = ns.Instances.PullOutcome({ stop = stop, outcome = ns.Plain(pull.outcome),
            killed = ns.Plain(pull.killed) == true }) or "open"
        if not ATTEMPTS[outcome] then outcome = "unknown" end
        scenes[i] = encounter and "encounter:" .. string.format("%.0f", encounter) or "attempt:" .. i
        local at = stop or observedStart
        local previous = encounter and failures[encounter]
        local earlierFailure = previous and observedStart and observedStart > previous.at and previous.id or nil
        local id = Add("attempt:" .. i, at, "attempt", scenes[i], name or L["An attempt"],
            { name = name or nil, outcome = outcome, start = observedStart, stop = stop, earlierFailure = earlierFailure },
            nil, nil, i)
        if id and encounter and outcome == "failure" then failures[encounter] = { id = id, at = at } end
        if id and name and outcome == "success" then victories[name] = true end
    end

    local deaths, loot = {}, {}
    for _, death in ipairs(visit.deathLog or {}) do
        local guid, time = ns.SafeGUID(death.guid), Time(death.time)
        if guid and time then
            local own = guid == owner
            local name = not own and (named[guid] or Name(guid, members[guid])) or nil
            local people = name and { [guid] = name } or nil
            local killer = ns.Plain(death.killer)
            killer = type(killer) == "table" and ns.Plain(killer.source) == "recap" and Text(killer.name) or nil
            local pullIndex = ID(death.pull)
            local scene = pullIndex and scenes[pullIndex] or "deaths"
            local pull = pullIndex and (visit.pulls or {})[pullIndex]
            local heading = pull and (ns.Plain(pull.secret) ~= true and Text(pull.name) or L["An attempt"]) or L["Deaths"]
            Add("death:" .. RowID(deaths, guid, time), time, "death", scene, heading,
                { name = name, own = own, killer = killer }, people)
        end
    end

    local function Item(slot, entry, guid, at, roll)
        local link = ns.Plain(entry.item)
        local item = type(link) == "string" and Text(link:match("|h%[(.-)%]|h") or link)
        if not item then return end
        local id = ID(entry.itemID) or ID(tonumber(link:match("|Hitem:(%d+)")))
        local own = guid == owner
        local name = not own and (named[guid] or Name(guid, members[guid])) or nil
        Add(slot, at, "item", "keepsakes", L["What we found"],
            { item = item, name = name, own = own, roll = roll },
            name and { [guid] = name } or nil, id and { [id] = item } or nil)
    end
    for _, entry in ipairs(visit.loot or {}) do
        local guid, at = ns.SafeGUID(entry.guid), Time(entry.time)
        if guid and at then Item("receipt:" .. RowID(loot, guid, at), entry, guid, at, false) end
    end
    for i, entry in ipairs(visit.rolls or {}) do
        local guid, at = ns.SafeGUID(entry.winner), Time(entry.time)
        -- A drop's time is its first observation. The winner may have
        -- arrived later, so this reads as roll context, not receipt timing.
        if guid and at then Item("roll:" .. i, entry, guid, at, true) end
    end

    local spanEnd
    for i, span in ipairs(visit.spans or {}) do
        local from, to = Time(span.from), Time(span.to)
        if i > 1 and from and spanEnd and spanEnd < from then
            Add("span:" .. i .. ":return", from, "passage", "threshold", L["At the entrance"], { returned = true })
        end
        if to and from and to >= from then
            Add("span:" .. i .. ":leave", to, "passage", "threshold", L["At the entrance"], { outside = true })
        end
        spanEnd = to
    end

    local finish = stopped or last
    for i, boss in ipairs(visit.bossesKilled or {}) do
        local name = Text(boss)
        -- This visit-level list can contain loot inferences and outcomes
        -- that could not be matched to an individual attempt.
        if name and not victories[name] then
            local inferred = ns.Plain(visit.inferred)
            local fromLoot = type(inferred) == "table" and ns.Plain(inferred[boss]) == "loot"
            Add("victory:" .. i, finish, "victory", "aftermath", L["Afterwards"], { name = name, loot = fromLoot }, nil, nil, i)
        end
    end

    local missing = Coverage(visit)
    if #missing > 0 then
        Add("coverage", finish, "coverage", "aftermath", L["Afterwards"], { parts = missing }, nil, nil, 99)
    end
    if open or spanEnd ~= stopped or not stopped then
        Add("end", finish, "passage", "aftermath", L["Afterwards"], { open = open }, nil, nil, 100)
    end
end

History.RegisterSource(function(owner, emit)
    for _, visit in ipairs(ns.Instances.All()) do
        if ns.SafeGUID(visit.me) == owner then Visit(owner, visit, emit) end
    end
end)
