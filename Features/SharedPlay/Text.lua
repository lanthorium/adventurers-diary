local _, ns = ...
local Play, Text = ns.SharedPlay, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Narrative = Text.Narrative

local WORDS = {
    wave = { title = L["A wave returned"], prose = L["%s and I waved to each other."],
        again = L["%s and I waved to each other again."], ledger = L["{You} exchanged waves with %s"], quiet = true,
        offered = L["I waved to %s, who waved back."], answered = L["%s waved to me, and I waved back."],
        offeredAfterAid = L["I waved to them, and they waved back."], answeredAfterAid = L["They waved to me, and I waved back."],
        continuation = L["Then we waved to each other."] },
    bow = { title = L["A bow returned"], prose = L["%s and I bowed to each other."],
        again = L["%s and I bowed to each other again."], ledger = L["{You} exchanged bows with %s"], quiet = true,
        offered = L["I bowed to %s, who bowed in return."], answered = L["%s bowed to me, and I bowed in return."],
        offeredAfterAid = L["I bowed to them, and they bowed in return."], answeredAfterAid = L["They bowed to me, and I bowed in return."],
        continuation = L["Then we bowed to each other."] },
    dance = { title = L["A dance together"], prose = L["I danced with %s."],
        again = L["I danced with %s again."], ledger = L["{You} danced with %s"],
        afterDrink = L["I danced with %s after our drink."], againAfterDrink = L["I danced with %s again after our drink."],
        continuation = L["We danced afterwards."], againContinuation = L["We danced again afterwards."] },
    cheer = { title = L["Cheers"], prose = L["I cheered with %s."],
        again = L["I cheered with %s again."], ledger = L["{You} cheered with %s"],
        afterDrink = L["I cheered with %s after our drink."], againAfterDrink = L["I cheered with %s again after our drink."],
        continuation = L["We cheered afterwards."], againContinuation = L["We cheered again afterwards."] },
    salute = { title = L["A salute returned"], prose = L["%s and I saluted each other."],
        again = L["%s and I saluted each other again."], ledger = L["{You} exchanged salutes with %s"], quiet = true,
        offered = L["I saluted %s, who saluted back."], answered = L["%s saluted me, and I saluted back."],
        offeredAfterAid = L["I saluted them, and they saluted back."], answeredAfterAid = L["They saluted me, and I saluted back."],
        continuation = L["Then we saluted each other."] },
    hug = { title = L["A hug"], prose = L["I shared a hug with %s."],
        again = L["I shared another hug with %s."], ledger = L["{You} shared a hug with %s"] },
    highfive = { title = L["High fives"], prose = L["I traded high fives with %s."],
        again = L["I traded high fives with %s again."], ledger = L["{You} traded high fives with %s"] },
    laugh = { title = L["A shared laugh"], prose = L["I laughed with %s."],
        again = L["I laughed with %s again."], ledger = L["{You} laughed with %s"] },
    thank = { title = L["A thank-you"], prose = L["%s thanked me."],
        continuation = L["They thanked me afterwards."], quiet = true },
}
local FIELDS = { "guid", "kind", "directed", "t", "yourAt", "theirAt", "gathering", "mapID", "subZone", "x", "y" }
local DRINK_FIELDS = { "guid", "t", "confirmedAt", "gathering", "mapID", "subZone", "x", "y" }

local function Reference(id) return id and (Play.row .. ":" .. id) end

local function Line(group, prior, drink, continuing)
    local words = WORDS[group.kind]
    local template = drink and (prior and words.againAfterDrink or words.afterDrink) or (prior and words.again or words.prose)
    local continuation = continuing and (prior and words.againContinuation or words.continuation)
    local record = group.records[1]
    if not prior and words.offered and group.person and record.directed then
        local yours, theirs = record.yourAt, record.theirAt
        if type(yours) == "number" and type(theirs) == "number" then
            if yours < theirs then
                template = words.offered
                if continuing == "aid" then continuation = words.offeredAfterAid end
            elseif theirs < yours then
                template = words.answered
                if continuing == "aid" then continuation = words.answeredAfterAid end
            end
        end
    end
    local line = continuation or Fmt(template, Text.List(group.names))
    local sources = {}
    for _, record in ipairs(group.records) do sources[#sources + 1] = { record = record, fields = FIELDS } end
    if prior then sources[#sources + 1] = { record = prior, fields = FIELDS } end
    if drink then sources[#sources + 1] = { record = drink, fields = DRINK_FIELDS } end
    local thanked = group.kind == "thank"
    local predicate = thanked and "social.thanked" or prior and "social.play-repeated" or "social.played-together"
    local form = thanked and "directed-thank-you" or drink and "recorded-play-after-shared-drink" or "recorded-shared-emotes"
    local claim = Narrative.Claim(predicate, form, group.at, line, sources,
        { activity = group.kind, counterpart = group.person, repeated = prior ~= nil, afterDrink = drink ~= nil })
    return line, claim
end

local function Groups(entry)
    local byID, ordered = {}, {}
    for _, record in ipairs(entry[Play.list] or {}) do
        local name = Text.Who(record.guid)
        if name and WORDS[record.kind] then
            local id = record.gathering or record.diaryRecordID
            local key = id or record
            local group = byID[key]
            if not group then
                group = { at = record.t, kind = record.kind, id = Reference(id),
                    records = {}, names = {}, people = {}, actors = {} }
                byID[key], ordered[#ordered + 1] = group, group
            end
            group.records[#group.records + 1] = record
            group.names[#group.names + 1] = Text.Written(name)
            group.people[#group.people + 1] = record.guid
            group.actors[record.guid] = true
        end
    end
    for _, group in ipairs(ordered) do
        table.sort(group.names)
        if #group.people == 1 then group.person = group.people[1] end
    end
    return ordered
end

local function SpokenTogether(opening, words, evidence)
    local scene, unit = opening.words .. " " .. words, {}
    -- Keep the pronoun with its antecedent in published text.
    local introduction = Narrative.Claim(opening.predicate, opening.form, opening.at,
        scene, opening.sources, opening.arguments, unit)
    evidence.words, evidence.unit = scene, unit
    return scene, "", nil, nil, { introduction, evidence }
end

local function AidThenGesture(scope, journey, guid, aid, at, gesture)
    if not (aid and guid == gesture.guid) then return end
    local words = WORDS[gesture.kind]
    local began = gesture.kind == "thank" and gesture.t
        or words and words.offered and gesture.directed
            and type(gesture.yourAt) == "number" and type(gesture.theirAt) == "number"
            and math.min(gesture.yourAt, gesture.theirAt)
    if not (type(began) == "number" and type(gesture.t) == "number"
        and at < began and began - at <= 30 and Play.SamePlace(aid, gesture)) then return end
    local stop = Narrative.RecordedStop(journey, aid, at, gesture, gesture.t)
    if stop and ns.History.Ref(stop)
        and #ns.JournalMemories.EncounterNotes(scope.me or ns.ownGUID, at, gesture.t + 1) == 0 then return stop end
end

function Play.GestureAfter(scope, journey, recipient, aid, at)
    if scope.kind ~= "day" then return end
    for _, gesture in ipairs(scope[Play.list] or {}) do
        if AidThenGesture(scope, journey, recipient, aid, at, gesture) then return true end
    end
end

local function JoinPlayScenes(scope, journey, phases, plan)
    if scope.kind ~= "day" or #(scope[Play.list] or {}) == 0 then return end
    for _, phase in ipairs(phases) do
        local ordered = {}
        for _, story in ipairs(plan.stories[phase]) do
            if not (plan.background and plan.background.skip[story]) then ordered[#ordered + 1] = story end
        end
        table.sort(ordered, Narrative.Earlier)
        for i = 2, #ordered do
            local previous, following = ordered[i - 1], ordered[i]
            local first, second = previous.greeting, following.greeting
            local aid, play = previous.gestureRecipient and previous.records[1], following.aidGesture
            local stop = aid and play and AidThenGesture(scope, journey, previous.gestureRecipient, aid, previous.at, play.records[1])
            if stop and #previous.records == 1 and not (previous.manuallyChosen or following.manuallyChosen or following.follow) then
                following.follow = function(before)
                    local opening = before.records[1] == aid and before.claims and before.claims[1]
                    if not opening or opening.words ~= before.text then return end
                    local words, evidence = Line(play, nil, nil, "aid")
                    evidence.sources[#evidence.sources + 1] = { record = stop, fields = { "from", "to", "mapID", "subZone" } }
                    return SpokenTogether(opening, words, evidence)
                end
            elseif first and second and first.kind ~= second.kind and first.person == second.person
                and not (previous.follow or previous.manuallyChosen or following.manuallyChosen) then
                local a, b = first.records[1], second.records[1]
                if a.t < math.min(b.yourAt, b.theirAt) and b.t - a.t <= 30 and Play.SamePlace(a, b)
                    and #ns.JournalMemories.EncounterNotes(scope.me or ns.ownGUID, a.t, b.t + 1) == 0 then
                    following.follow = function(before)
                        local opening = before.records and before.records[1] == a and before.claims and before.claims[1]
                        if not opening or opening.words ~= before.text then return end
                        local words, evidence = Line(second, nil, nil, true)
                        return SpokenTogether(opening, words, evidence)
                    end
                end
            end
        end
    end
end

local function Visible(record)
    return not record.hidden and not (type(record.custom) == "table" and record.custom.hidden)
end

-- These domains are capped. Select candidates directly from their sources
-- so each paragraph does not build a new history index. The claim and link
-- bind to the selected facts by their normal history references.
local function Earlier(group, journey)
    if not group.person or not WORDS[group.kind].again then return end
    local before = ns.DayStart(group.at)
    local records = ns.Journey.List(journey, Play.list)
    for i = #records, 1, -1 do
        local record = records[i]
        if record.t < before and record.guid == group.person and record.kind == group.kind
            and Visible(record) and ns.History.Ref(record) then return record end
    end
end

local function RecentDrink(group, entry, journey)
    if not group.person or not WORDS[group.kind].afterDrink or not ns.SharedDrinks then return end
    local play = group.records[1]
    if not (play.x and play.y and play.yourAt and play.theirAt) then return end
    local before = math.min(play.yourAt, play.theirAt)
    local from = math.max(entry.from or 0, before - 120)
    local records = ns.Journey.List(journey, ns.SharedDrinks.list)
    for i = #records, 1, -1 do
        local record = records[i]
        local at = record.confirmedAt or not record.gathering and record.t
        if at and at >= from and at < before and record.guid == group.person
            and record.x and record.y and Visible(record) and Play.SamePlace(record, play)
            and ns.History.Ref(record) then return record end
    end
end

Play.history.historyLabel = L["Shared play"]
Play.history.historyWords = function(record, row)
    local name = WORDS[record.kind] and Text.Who(record.guid)
    if not name then return end
    local words, claim = Line({ kind = record.kind, names = { Text.Written(name) }, records = { record },
        at = row.at, person = record.guid })
    claim.sources[1].ref = row.ref
    return words, record.guid, { claim }
end

ns.Rows.Register(Play.row, {
    proximity = true,
    icon = "together",
    moment = function() return true end,
    anchorID = function(row) return row.context and row.context.source end,
    reason = function(row)
        local words = row.context and WORDS[row.context.kind]
        return words and words.title or L["A moment together"]
    end,
    text = function(row, guid)
        local words, name = row.context and WORDS[row.context.kind], Text.Who(guid)
        if words and words.ledger and name then return ns.UI.Format.You(row.me, Fmt(words.ledger, name)) end
        return L["A moment together"]
    end,
})

Text.RegisterLines(Play.row, { at = 71.5,
    lines = function(entry)
        local lines, claims = {}, {}
        for _, group in ipairs(Groups(entry)) do
            local line, claim = Line(group)
            lines[#lines + 1], claims[#claims + 1] = line, claim
        end
        return #lines > 0 and table.concat(lines, " ") or nil, nil, claims
    end,
    episodes = function(entry, journey, add)
        for _, group in ipairs(Groups(entry)) do
            local earlier, drink = Earlier(group, journey), RecentDrink(group, entry, journey)
            local line, claim = Line(group, earlier, drink)
            local beat = { id = group.id, title = WORDS[group.kind].title, text = line, claims = { claim },
                at = group.at, priority = WORDS[group.kind].quiet and 53 or 78,
                relationshipDeed = group.kind ~= "thank" and "shared" or nil,
                records = group.records, person = group.person, people = group.people, actors = group.actors }
            local record = group.records[1]
            if group.person and (group.kind == "thank" or WORDS[group.kind].offered) then beat.aidGesture = group end
            if not earlier and WORDS[group.kind].quiet and group.person and record.directed and not record.instanceID
                and record.x and record.y and type(record.yourAt) == "number" and type(record.theirAt) == "number" then
                beat.greeting = group
            end
            if drink then
                beat.follow = function(previous)
                    local opening = previous.claims and previous.claims[1]
                    if beat.manuallyChosen or previous.manuallyChosen or previous.kind ~= ns.SharedDrinks.row
                        or #previous.records ~= 1 or previous.records[1] ~= drink
                        or not opening or opening.words ~= previous.text then return end

                    local words, evidence = Line(group, earlier, drink, true)
                    return SpokenTogether(opening, words, evidence)
                end
            end
            if earlier then
                local owner, ref = entry.me or ns.ownGUID, ns.History.Ref(earlier)
                Text.LinkEarlier(beat, journey, Play.list, earlier, group.at, L["Read the earlier gathering"])
                local available = beat.relatedAvailable
                beat.relatedAvailable = function()
                    if not available() then return false end
                    local fact = ns.History.Resolve(owner, ref)
                    return fact and fact.record == earlier and not fact.hidden
                end
            end
            add(Text.Story(beat))
        end
    end,
    refinePlan = JoinPlayScenes,
})

ns.SharedStories.Register(function(item, guid, owner, add)
    local name = Text.Who(guid)
    if not name then return end
    local function Include(row)
        if not row or row.type ~= Play.row or row.me ~= owner then return end
        local context = row.context or {}
        local words = WORDS[context.kind]
        if words then add({ kind = Play.row, source = row, at = context.at or row.time,
            title = words.title, priority = 70, relationshipDeed = "shared",
            encounterRef = Reference(context.id), encounterAt = context.at or row.time,
            words = function() return Fmt(words.prose, name) end }) end
    end
    Include(item.row)
    for _, child in ipairs(item.all or {}) do Include(child.row) end
end)
