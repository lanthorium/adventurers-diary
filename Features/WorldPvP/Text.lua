local _, ns = ...
local WorldPvP, Text = ns.WorldPvP, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt
local Narrative = Text.Narrative

local function Reading(record, forEdition)
    local guid = record.guid
    local name = (not forEdition or ns.Diary.IsDiary(guid)) and Text.Who(guid)
    local who = name and Text.Written(name)
    local clauses, claims = {}, {}
    local function Bind(words, predicate, fields, arguments, unit)
        if who then fields[#fields + 1] = "guid" end
        claims[#claims + 1] = Narrative.Claim(predicate, "recorded-world-pvp-contact", record.t, words,
            { { record = record, fields = fields } }, arguments or { opponent = who and guid or nil }, unit)
    end
    local function Say(words, predicate, fields, arguments, unit)
        clauses[#clauses + 1] = words
        Bind(words, predicate, fields, arguments, unit)
    end

    if record.incomingInterrupt and record.outgoingInterrupt then
        local incoming, outgoing = record.incomingInterrupt.at, record.outgoingInterrupt.at
        local words = who and Fmt(L["%s and I interrupted each other’s casts."], who)
            or L["Another player and I interrupted each other’s casts."]
        if who and type(incoming) == "number" and type(outgoing) == "number" then
            if incoming < outgoing then
                words = Fmt(L["%s interrupted my cast. I interrupted theirs later."], who)
            elseif outgoing < incoming then
                words = Fmt(L["I interrupted %s’s cast. They interrupted mine later."], who)
            end
        end
        local unit = {}
        Say(words, "pvp.interrupted", { "incomingInterrupt" }, nil, unit)
        Bind(words, "pvp.interrupted-opponent", { "outgoingInterrupt" }, nil, unit)
    elseif record.incomingInterrupt then
        local creature = record.npcName and Text.KillerName({ name = record.npcName })
        local low = record.healthAtPct and record.healthAtPct <= 25
        if who and creature then
            Say(Fmt(L["%1$s interrupted my cast while I was fighting %2$s."], who, Text.Written(creature)),
                "pvp.interrupted", { "incomingInterrupt", "npcID", "npcName" },
                { opponent = guid, creature = record.npcID })
        elseif low then
            Say(who and Fmt(L["%s interrupted my cast while I was low on health."], who)
                or L["Another player interrupted my cast while I was low on health."],
                "pvp.interrupted", { "incomingInterrupt", "healthAtPct" })
        else
            Say(who and Fmt(L["%s interrupted my cast."], who) or L["Another player interrupted my cast."],
                "pvp.interrupted", { "incomingInterrupt" })
        end
        if who and creature and low then
            Say(L["I was low on health at the time."], "pvp.health-at-interruption",
                { "incomingInterrupt", "healthAtPct" })
        end
    elseif record.damageTaken and record.damageDealt then
        local words = who and Fmt(L["I traded blows with %s."], who) or L["I traded blows with another player."]
        local unit = {}
        Say(words, "pvp.incoming-damage", { "damageTaken" }, nil, unit)
        Bind(words, "pvp.outgoing-damage", { "damageDealt" }, nil, unit)
    elseif record.damageTaken then
        if record.survived then
            Say(who and Fmt(L["%s hit me, and I made it through the fight."], who)
                or L["Another player hit me, and I made it through the fight."],
                "pvp.incoming-damage", { "damageTaken", "survived", "combatEndedAt" })
        else
            Say(who and Fmt(L["%s hit me."], who) or L["Another player hit me."],
                "pvp.incoming-damage", { "damageTaken" })
        end
    elseif record.outgoingInterrupt then
        Say(who and Fmt(L["I interrupted %s’s cast."], who) or L["I interrupted another player’s cast."],
            "pvp.interrupted-opponent", { "outgoingInterrupt" })
    elseif record.damageDealt then
        Say(who and Fmt(L["I landed a hit on %s."], who) or L["I landed a hit on another player."],
            "pvp.outgoing-damage", { "damageDealt" })
    end
    if #clauses == 0 then return end

    return table.concat(clauses, " "), claims, who and guid or nil, who
end

local function Details(record)
    local detail, claims = {}, {}
    local function Add(words, predicate, fields, at)
        local i = #detail + 1
        detail[i] = words
        claims[i] = { Narrative.Claim(predicate, "recorded-world-pvp-detail", at or record.t, words,
            { { record = record, fields = fields } }) }
    end
    if record.healthAtPct and record.incomingInterrupt then
        Add(Fmt(L["I had %d%% health when my cast was interrupted."], record.healthAtPct),
            "pvp.health-at-interruption", { "incomingInterrupt", "healthAtPct" })
    end
    if record.damageTaken and record.incomingInterrupt then
        Add(L["I also took damage from the same player during the fight."],
            "pvp.incoming-damage", { "incomingInterrupt", "damageTaken", "guid" })
    end
    if record.survived and (record.incomingInterrupt or record.damageTaken and record.damageDealt) then
        Add(L["I was still alive when combat ended."], "pvp.survived",
            { "survived", "combatEndedAt" }, record.combatEndedAt)
    end
    return detail, claims
end

local function Repeat(words, claims, record, prior, guid)
    if not (prior and prior.kind == "contact") then return words end
    local earlier = prior.record
    local fields = { "guid", "t", "combatStartedAt", "combatEndedAt" }
    local line
    if earlier.damageTaken and earlier.damageDealt then
        fields[#fields + 1], fields[#fields + 2] = "damageTaken", "damageDealt"
        line = L["We’d traded blows before."]
    elseif earlier.incomingInterrupt then
        fields[#fields + 1] = "incomingInterrupt"
        line = L["They’d interrupted one of my casts before."]
    elseif earlier.outgoingInterrupt then
        fields[#fields + 1] = "outgoingInterrupt"
        line = L["I’d interrupted one of their casts before."]
    elseif earlier.damageTaken then
        fields[#fields + 1] = "damageTaken"
        line = L["They’d hit me in an earlier fight."]
    else
        fields[#fields + 1] = "damageDealt"
        line = L["I’d hit them in an earlier fight."]
    end
    claims[#claims + 1] = Narrative.Claim("pvp.repeated-contact", "earlier-world-pvp-contact", record.t, line,
        { { record = record, fields = { "guid", "t" } }, { record = earlier, fields = fields } },
        { opponent = guid })
    return words .. " " .. line
end

local function ResultEpisodes(entry, journey, add)
    local mutual, single = WorldPvP.MutualPairs(entry, journey)
    for _, pair in ipairs(mutual) do
        local guid = pair.opponent
        local name = (not entry.forEdition or ns.Diary.IsDiary(guid)) and Text.Who(guid)
        local who = name and Text.Written(name)
        local at = math.min(pair.kill.t, pair.death.t)
        local fields = { "t", "outcome", "encounterID" }
        local function Write(place, segment)
            local template = who and L["%1$s and I landed killing blows on each other %2$s.##zone"]
                or L["Another player and I landed killing blows on each other %s.##zone"]
            local english = template == "%1$s and I landed killing blows on each other %2$s."
                or template == "Another player and I landed killing blows on each other %s."
            local where = place and Narrative.Place(place, english)
            local line
            if where then
                line = who and Fmt(template, who, where) or Fmt(template, where)
            else
                line = who and Fmt(L["%s and I landed killing blows on each other."], who)
                    or L["Another player and I landed killing blows on each other."]
            end
            local unit, arguments = {}, { opponent = who and guid or nil }
            local claims = {
                Narrative.Claim("pvp.victory", "two-confirmed-world-pvp-outcomes", pair.kill.t, line,
                    { { record = pair.kill, fields = fields } }, arguments, unit),
                Narrative.Claim("pvp.defeat", "two-confirmed-world-pvp-outcomes", pair.death.t, line,
                    { { record = pair.death, fields = fields } }, arguments, unit),
            }
            if where then
                claims[#claims + 1] = Narrative.PlaceClaim("pvp.place", "recorded-fight-place",
                    pair.kill, place, segment, pair.kill.t, line, unit)
            end
            return line, claims
        end
        local line, claims = Write()
        local details, evidence, records = {}, {}, {}
        local function Outcome(words, predicate, record)
            local i = #details + 1
            details[i], records[i] = words, record
            evidence[i] = { Narrative.Claim(predicate, "recorded-player-fight", record.t, words,
                { { record = record, fields = fields } }, { opponent = who and guid or nil }) }
        end
        Outcome(who and Fmt(L["I landed the killing blow on %s."], who) or L["I landed a killing blow."],
            "pvp.victory", pair.kill)
        Outcome(who and Fmt(L["%s landed the killing blow on me."], who)
            or L["Another player landed the killing blow on me."], "pvp.defeat", pair.death)
        add(Text.Story({ text = line, title = who or L["Open-world PvP"], person = who and guid or nil,
            at = at, endAt = math.max(pair.kill.t, pair.death.t), priority = 79,
            records = { pair.kill, pair.death }, claims = claims,
            sources = details, sourceClaims = evidence, sourceRecords = records, relationshipDeed = "opposition",
            placeReading = { record = pair.kill, write = Write } }))
    end
    for _, outcome in ipairs(single) do
        local mark, guid = outcome.mark, outcome.guid
        local name = (not entry.forEdition or ns.Diary.IsDiary(guid)) and Text.Who(guid)
        local who = name and Text.Written(name)
        local won = mark.outcome == "won"
        local words
        if won then
            words = who and Fmt(L["I landed the killing blow on %s."], who) or L["I landed a killing blow."]
        else
            words = who and Fmt(L["%s landed the killing blow on me."], who)
                or L["Another player landed the killing blow on me."]
        end
        local claim = Narrative.Claim(won and "pvp.victory" or "pvp.defeat", "recorded-player-fight", mark.t, words,
            { { record = mark, fields = { "t", "outcome" } } }, { opponent = who and guid or nil })
        add(Text.Story({ text = words, title = who or L["Open-world PvP"], person = who and guid or nil,
            at = mark.t, priority = 62, records = { mark }, claims = { claim },
            relationshipDeed = won and "opposition" or "harm" }))
    end
end

WorldPvP.contactHistory.historyLabel = L["Open-world PvP"]
WorldPvP.contactHistory.historyWords = function(record, row)
    local words, claims, guid = Reading(record)
    for _, claim in ipairs(claims or {}) do claim.sources[1].ref = row.ref end
    return words, guid, claims
end

local ContactEpisodes = Text.RecordEpisodes(WorldPvP.contacts, 64, function(record, entry, journey)
    local words, claims, guid, who = Reading(record, entry.forEdition)
    if not words then return end
    local earlier = guid and WorldPvP.PriorEncounter(journey, guid, record.t, record.combatStartedAt)
    words = Repeat(words, claims, record, earlier, guid)
    local sources, sourceClaims = Details(record)
    return Text.Story({ text = words, title = who or L["Open-world PvP"], person = guid,
        claims = claims, questInterlude = true, sources = sources, sourceClaims = sourceClaims,
        relationshipDeed = (record.incomingInterrupt or record.damageTaken) and "harm" or "opposition" })
end)

Text.RegisterLines("pvp-contact", {
    at = 74,
    lines = function(entry)
        local lines, records, claims = {}, {}, {}
        for _, record in ipairs(entry[WorldPvP.contacts] or {}) do
            local words, facts = Reading(record, entry.forEdition)
            if words then
                lines[#lines + 1], records[#records + 1] = words, record
                for _, fact in ipairs(facts) do claims[#claims + 1] = fact end
            end
        end
        return #lines > 0 and table.concat(lines, " ") or nil, records, claims
    end,
    episodes = function(entry, journey, add)
        ContactEpisodes(entry, journey, add)
        ResultEpisodes(entry, journey, add)
    end,
})

Text.RegisterLines("pvp-aid", { at = 74.1, lines = function() end,
    detailMoments = function(entry, _, add)
        for _, aid in ipairs(entry.combatAid or {}) do
            local contact = WorldPvP.AidContact(entry, aid)
            local words = contact and ns.Witnesses.JournalAid(aid)
            if words then
                local c = aid.row.context
                local ref = ("witness-aid:%s:%s:%s"):format(aid.t, c.started, aid.guid)
                local claim = Narrative.Claim("pvp.received-aid", "recorded-aid-in-pvp-window", aid.t, words, {
                    { record = aid.row, fields = { "me", "time", "mapID", "context.method", "context.action",
                        "context.amount", "context.started", "context.ended", "context.meterSession" } },
                    { record = contact, fields = { "mapID", "combatStartedAt", "combatEndedAt", "meterSession" } },
                }, { helper = aid.guid })
                add({ encounter = { ref = ref, at = aid.t, mapID = contact.mapID },
                    words = words, claims = { claim }, recordedDetail = true })
            end
        end
    end,
})

local function FightReading(mark, opponent, title, grouped, row, byName, prior)
    local lost = mark.outcome == "lost"
    return function(place, segment)
        local words, english
        if place then
            words = lost and L["%1$s killed me %2$s.##zone"]
                or grouped and L["My group beat %1$s %2$s.##zone"]
                or title and L["I beat %1$s %2$s.##zone"] or L["I was on the winning side of a fight %s.##zone"]
            english = words == "%1$s killed me %2$s." or words == "My group beat %1$s %2$s." or words == "I beat %1$s %2$s."
                or words == "I was on the winning side of a fight %s."
        end
        local where = place and Narrative.Place(place, english)
        if where then
            words = title and Fmt(words, title, where) or Fmt(words, where)
        elseif title then
            words = lost and Fmt(L["%s killed me."], title) or grouped and Fmt(L["My group beat %s."], title)
                or Fmt(L["I %s."], Fmt(L["beat %s"], title))
        else
            words = L["I was on the winning side of a fight."]
        end
        if byName then
            words = Fmt(L["%1$s %2$s landed the killing blow."], words, byName)
        elseif prior then
            words = Fmt(L["%s Last time, I was the one who fell.##pvp-comeback"], words)
        end
        local unit = {}
        local sources = { { record = mark, fields = { "outcome", "t" } } }
        if row then
            sources[2] = { record = row, fields = { "fightMarkID", lost and "context.probable" or "context.by" } }
        end
        if prior then sources[#sources + 1] = { record = prior.record, fields = { "outcome", "t", "guid" } } end
        local predicate = lost and "pvp.defeat" or "pvp.victory"
        local claims = { Narrative.Claim(predicate, "recorded-player-fight", mark.t, words, sources,
            { opponent = opponent, killer = byName and grouped or nil, comeback = prior and true or nil }, unit) }
        if where then
            claims[2] = Narrative.PlaceClaim("pvp.place", "recorded-fight-place", mark, place, segment, mark.t, words, unit)
        end
        return words, claims
    end
end

local function QuietFights(scope, journey, add)
    if scope.kind ~= "day" or scope.forRepair or not next(scope.fights or {}) then return end
    local index = ns.Journey.FightIndex()
    local contactDays = {}
    for _, contact in ipairs(scope[WorldPvP.contacts] or {}) do
        contactDays[ns.DayStart(contact.t)] = true
    end
    for _, mark in ipairs(scope.fights or {}) do
        local won = mark.outcome == "won"
        local id = ns.JourneyID(mark.diaryRecordID)
        local guid = id and ns.Journey.FightWho(mark, index)
        local waryLoss = mark.outcome == "lost" and ns.StoryInterest.RelationshipBonus(guid, "harm") > 0
        if id and (won or waryLoss) then
            local title, opponent, credited
            -- A stranger's name can be read from the buffer while it is
            -- available. Only a kept person's name can enter an edition.
            local name = guid and (not scope.forEdition or ns.Diary.IsDiary(guid)) and Text.Who(guid)
            if name then
                local result = won and "kill" or "death"
                for _, row in ipairs(ns.Interactions.For(guid) or {}) do
                    if row.fightMarkID == mark.diaryRecordID and row.me == (scope.me or ns.ownGUID)
                        and ns.Rows.Get(row.type).fight == result and not (row.context and row.context.probable) then
                        title, opponent, credited = Text.Written(name), guid, row
                        break
                    end
                end
            end
            if won or credited then
                local grouped = credited and credited.context and credited.context.by
                local activePvP = contactDays[ns.DayStart(mark.t)]
                local byName = activePvP and grouped and (not scope.forEdition or ns.Diary.IsDiary(grouped)) and Text.Who(grouped)
                local earlier = won and not grouped and opponent and WorldPvP.PriorEncounter(journey, opponent, mark.t)
                local prior = earlier and earlier.kind == "death" and earlier or nil
                local reading = FightReading(mark, opponent, title, grouped, credited,
                    byName and Text.Written(byName), prior)
                local words, claims = reading()
                add(Text.Story({ text = words, claims = claims, at = mark.t,
                    title = title or L["A fight in the open world"], records = { mark }, person = opponent,
                    relationshipDeed = waryLoss and "harm" or not grouped and "opposition" or nil,
                    priority = activePvP and 61 or 39, quietFight = not activePvP,
                    placeReading = { record = mark, write = reading } }))
            end
        end
    end
end

Text.RegisterLines("quiet-fight", { at = 74.2, lines = function() end, episodes = QuietFights })
