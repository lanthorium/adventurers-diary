local _, ns = ...
local Stories, Text = ns.CombatStories, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local DEEDS = {
    heal = { mine = L["{You} healed %s."], theirs = L["%1$s healed %2$s."],
        spell = L["%1$s healed %2$s with %3$s."] },
    absorb = { mine = L["{You} shielded %s."], theirs = L["%1$s shielded %2$s."],
        spell = L["%1$s shielded %2$s with %3$s."] },
    dispel = { mine = L["{You} dispelled a harmful effect on %s."], theirs = L["%1$s dispelled a harmful effect on %2$s."] },
}

local function Name(guid)
    local name = guid and ns.Characters.FullName(guid)
    return name and Text.Written(name) or nil
end

local function SpellName(spellID)
    local name = spellID and C_Spell and C_Spell.GetSpellName
        and ns.Plain(C_Spell.GetSpellName(spellID))
    if type(name) == "string" and name ~= "" then return Text.Written(name) end
end

local function AidWords(fact, owner)
    local target = Name(fact.recipient)
    local actor = Name(fact.actor)
    if not target or (fact.actor and not actor) then return end
    if fact.action == "kill" then
        local foe = Text.KillerName(fact)
        if fact.grouped and not actor then
            return foe and Fmt(ns.UI.Format.You(owner, L["{You} brought down %1$s with %2$s in the party."]),
                Text.Written(foe), target)
                or Fmt(ns.UI.Format.You(owner, L["{You} brought down a creature with %s in the party."]), target)
        end
        if foe then
            foe = Text.Written(foe)
            return actor and Fmt(L["%1$s killed %2$s that had gone for %3$s."], actor, foe, target)
                or Fmt(ns.UI.Format.You(owner, L["{You} killed %1$s that had gone for %2$s."]), foe, target)
        end
        return actor and Fmt(L["%1$s killed a creature that had gone for %2$s."], actor, target)
            or Fmt(ns.UI.Format.You(owner, L["{You} killed a creature that had gone for %s."]), target)
    end
    local deed = DEEDS[fact.action]
    if not deed then return end
    local spell = deed.spell and SpellName(fact.spellID)
    if spell then
        return Fmt(deed.spell, actor or ns.UI.Format.You(owner, L["{You}"]), target, spell)
    end
    return actor and Fmt(deed.theirs, actor, target) or Fmt(ns.UI.Format.You(owner, deed.mine), target)
end

local JOURNAL_DEEDS = {
    heal = { L["I healed %s."], L["%1$s healed %2$s."], returned = L["I went back and healed %s."] },
    absorb = { L["I shielded %s."], L["%1$s shielded %2$s."], returned = L["I went back and shielded %s."] },
    dispel = { L["I removed a harmful effect from %s."], L["%1$s removed a harmful effect from %2$s."],
        returned = L["I went back and removed a harmful effect from %s."] },
}

local LOCAL_AID = {
    heal = { L["I healed %1$s during a fight %2$s.##zone"], L["In another fight, I healed %s."] },
    absorb = { L["I shielded %1$s during a fight %2$s.##zone"], L["In another fight, I shielded %s."] },
    dispel = { L["I removed a harmful effect from %1$s during a fight %2$s.##zone"],
        L["In another fight, I removed a harmful effect from %s."] },
}
local LOCAL_KILL = {
    L["I killed %1$s that had gone for %2$s during a fight %3$s.##zone"],
    L["In another fight, I killed %1$s that had gone for %2$s."],
}
local LOCAL_PARTY_KILL = {
    L["I brought down %1$s %3$s with %2$s in the party.##zone"],
    L["In another fight, I brought down %1$s with %2$s in the party."],
}

local function AidSource(fight, fact)
    return { record = fight, collection = "aids", match = { at = fact.at, recipient = fact.recipient, action = fact.action },
        fields = { "$record.started", "$record.ended", "$record.result", "$record.mapID", "$record.subZone",
            "at", "recipient", "action", "actor", "grouped", "name", "npcID", "bare", "rank" } }
end

local function LocalDeed(fight, fact)
    if fact.actor or not fact.at or fact.at < fight.started or fact.at > fight.ended then return end
    local place, target = Text.Narrative.Place(fight), Name(fact.recipient)
    if not (place and target) then return end
    local short = ns.Characters.Name(fact.recipient)
    local followTarget = short and Text.Written(short) or target
    local forms = LOCAL_AID[fact.action]
    local lead, follow
    if forms then
        lead, follow = Fmt(forms[1], target, place), Fmt(forms[2], followTarget)
    elseif fact.action == "kill" then
        local enemy = Text.KillerName(fact)
        if not enemy then return end
        forms = fact.grouped and LOCAL_PARTY_KILL or LOCAL_KILL
        local foe = Text.Written(enemy)
        lead, follow = Fmt(forms[1], foe, target, place), Fmt(forms[2], foe, followTarget)
    else
        return
    end
    return { record = fight, recipient = fact.recipient, lead = lead, follow = follow, source = AidSource(fight, fact),
        predicate = fact.action == "kill" and "combat.killed" or "combat.aided" }
end

local function JournalAid(fact, returning)
    local target, actor = Name(fact.recipient), Name(fact.actor)
    if not target or (fact.actor and not actor) then return end
    if fact.action == "kill" then
        local enemy = Text.KillerName(fact)
        local foe = enemy and Text.Written(enemy) or L["a creature"]
        if fact.grouped and not actor then
            return Fmt(L["I brought down %1$s with %2$s in the party."], foe, target)
        end
        return actor and Fmt(L["%1$s killed %2$s that had gone for %3$s."], actor, foe, target)
            or Fmt(L["I killed %1$s that had gone for %2$s."], foe, target)
    end
    local deed = JOURNAL_DEEDS[fact.action]
    if not deed then return end
    local spell = SpellName(fact.spellID)
    local detail = spell and (actor and Fmt(L["%1$s used %2$s on %3$s."], actor, spell, target)
        or Fmt(L["I used %1$s on %2$s."], spell, target))
    return actor and Fmt(deed[2], actor, target) or Fmt(returning and deed.returned or deed[1], target), detail
end

ns.Rows.Register("combat_aid_given", {
    plate = 3, icon = "together",
    moment = function() return true end,
    reason = L["you helped them in a fight"],
    anchorID = function(row) return row.context and ns.JourneyID(row.context.encounter) end,
    text = function(row, guid)
        local c = row.context or {}
        return AidWords({ recipient = guid, action = c.action, spellID = c.spellID,
            name = c.name, rank = c.rank, grouped = c.grouped }, row.me)
            or ns.UI.Format.You(row.me, L["{You} helped someone in a fight."])
    end,
})

local function Real(rec)
    return not (rec.custom or rec.customOf or rec.inserted)
end

local function Between(at, scope)
    return at >= (scope.from or -math.huge) and at < (scope.to or math.huge)
end

local function Encounters(scope, journey)
    local ordered, byID = {}, {}
    local fights = journey and Stories.List(journey) or scope.combatEncounters or {}
    for _, fight in ipairs(fights) do
        local at = fight.ended or fight.t
        if fight.diaryRecordID and type(at) == "number" and Between(at, scope) then
            local group = { fight = fight, at = at, records = { fight }, aids = {}, quests = {} }
            byID[fight.diaryRecordID] = group
            ordered[#ordered + 1] = group
        end
    end
    local function Attach(list, key, accept)
        for _, rec in ipairs(list or {}) do
            local group = byID[rec.encounter or rec.encounterID]
            if group and (Real(rec) or key == "pull" and rec.confirmed) and (not accept or accept(rec)) then
                if key == "quests" then group.quests[#group.quests + 1] = rec
                else group[key] = group[key] or rec end
            end
        end
    end
    -- The quest writer owns a synced completion as a separate sentence.
    -- Keep the peer source out of unrelated fight paragraphs and editions.
    Attach(scope.questEpisodes, "quests", function(rec)
        return rec.state == "objectivesMet" and rec.title and not Text.PartyQuestObjectiveReports(scope, rec)
    end)
    Attach(scope.deathDetails, "death")
    Attach(scope.observedDeaths, "death")
    Attach(scope.badPulls, "pull")
    Attach(scope.travels, "travel", function(rec) return rec.retreated end)
    Attach(scope.workmanship, "bandage", function(rec) return rec.kind == "apply" and rec.patient and Name(rec.patient) end)
    for _, w in ipairs(scope.combatAid or scope.observedAid or {}) do
        local c = w.row.context
        local group = byID[c.encounter]
        if group and Name(w.guid) then group.aids[#group.aids + 1] = w end
    end
    return ordered
end

local function Joined(guid, owner, at)
    if not (owner and guid) then return end
    local met
    for _, session in ipairs(ns.Sessions.For(guid)) do
        local p = session.participants and session.participants[guid]
        if session.me == owner and session.source == "group" and p and p.since
            and p.since > at then
            if p.since - at <= 15 * 60 or (met and met ~= session.id) then return p.since end
            met = session.id
        end
    end
end

local function Mentioned(group, guid)
    for _, w in ipairs(group.aids) do if w.guid == guid then return true end end
    return false
end

function Stories.DeathWords(death)
    local environment = Text.EnvironmentalDeathWords(death)
    if environment then return environment end
    local killer = death and not (death.probable or death.environment) and
        (death.killerGUID and Name(death.killerGUID) or Text.KillerName(death))
    local line = L["I died in the fight."]
    if not killer then return line end
    local foe = Text.Written(killer)
    if death.periodicAfterKill then line = Fmt(L["I died after %s fell."], foe) end
    local detail = death.spell and Fmt(L["%1$s killed me with %2$s."], foe, Text.Written(death.spell))
        or Fmt(L["%s killed me."], foe)
    return line, Text.Capital(detail)
end

local function RoutinePartyKill(fact)
    return fact.action == "kill" and fact.grouped and (not fact.rank or fact.rank == "normal")
        and not (fact.returned or fact.recipientFell)
end

local function BackgroundKill(fact)
    return fact.action == "kill" and fact.grouped
        and (not fact.rank or fact.rank == "normal" or fact.rank == "elite")
        and not (fact.returned or fact.recipientFell)
end

local function PartyKill(event, fight, fact, at, companion, actor, source)
    if not (BackgroundKill(fact) and Real(fight) and fight.result == "left" and not fight.instanceID
        and type(fact.npcID) == "number" and type(fact.name) == "string" and fact.name ~= ""
        and not fact.bare and not fact.name:find("^[Tt]he ") and type(at) == "number"
        and fight.started and fight.ended and fight.started <= at and at <= fight.ended) then return end
    local name = Name(companion)
    if not name then return end
    event.partyKill = { npc = fact.npcID, foe = fact.name, guid = companion, name = name, actor = actor, source = source }
    event.claims = { Text.Narrative.Claim("combat.killed", "recorded-party-kill-receipt", at,
        event.text, { source }, { creature = fact.npcID, companion = companion }) }
end

local function OwnPartyKillSource(fight, fact)
    -- Older aids lack a victim identity. The slice must still resolve to
    -- exactly one receipt, even when two kills share a whole-second stamp.
    for _, other in ipairs(fight.aids) do
        if other ~= fact and other.at == fact.at and other.recipient == fact.recipient
            and other.action == fact.action then return end
    end
    return AidSource(fight, fact)
end

-- Receipt order comes from the scene planner. A named finishing blow earns
-- shared action. The recipient of the owner's kill only supplies company.
function Text.PartyHunt(events, first, last, owner)
    local hunt = events[first].fact.partyKill
    local company, fighters, seenCompany, seenFighters = {}, {}, {}, {}
    local own = 0
    for i = first, last do
        local kill = events[i].fact.partyKill
        if not seenCompany[kill.guid] then
            for _, row in ipairs(ns.Interactions.For(kill.guid) or {}) do
                if row.me == owner and (row.type == "group_join" or row.type == "group_leave")
                    and row.time >= events[first].at and row.time <= events[last].at then return end
            end
            company[#company + 1], seenCompany[kill.guid] = kill.name, true
        end
        if not kill.actor then
            own = own + 1
        elseif not seenFighters[kill.guid] then
            fighters[#fighters + 1], seenFighters[kill.guid] = kill.name, true
        end
    end
    if own == 0 then return end
    local foe = Text.Written(Text.Plural(hunt.foe))
    local shared = #fighters > 0
    local words = shared and Fmt(L["I fought %1$s alongside %2$s."], foe, Text.List(fighters))
        or Fmt(L["I brought down %1$s while grouped with %2$s."], foe, Text.List(company))
    local claims, unit = {}, {}
    for i = first, last do
        local event = events[i]
        local kill = event.fact.partyKill
        claims[#claims + 1] = Text.Narrative.Claim("combat.killed",
            shared and "recorded-party-kills" or "recorded-kills-with-party", event.at, words,
            { kill.source }, { creature = hunt.npc, companion = kill.guid }, unit)
    end
    return words, claims, { npc = hunt.npc, foe = hunt.foe, mapID = events[first].encounter.mapID,
        company = seenCompany, fighters = seenFighters }
end

local function Composition(group, scope, journey)
    local fight, pull, travel = group.fight, group.pull, group.travel
    local death = group.death
    local died = death or fight.result == "died" or pull and pull.outcome == "died"
    local parts = pull and ns.BadPulls.Parts(pull, scope, death)
    local ordinary = not (died or pull or travel or group.bandage)
    local canFocus = ordinary or pull and pull.outcome == "observed"
        and not (died or travel or group.bandage or parts and parts.outcome)
    local people, named, words, events, actors = {}, {}, {}, {}, {}
    local sources, aftermath, reunionAt = {}, nil, nil
    local fightRange = { id = fight.diaryRecordID, started = fight.started or fight.t, ended = group.at,
        subZone = fight.subZone, mapID = fight.mapID }
    local function Person(guid)
        if not guid then return end
        if not named[guid] then
            named[guid] = true
            people[#people + 1] = guid
        end
    end
    local function Add(line, rec, at)
        if not line then return end
        words[#words + 1] = line
        local event = { text = line, at = at or group.at, record = rec or fight,
            encounter = fightRange, fightContext = true }
        events[#events + 1] = event
        if rec then group.records[#group.records + 1] = rec end
        return event
    end
    local function AddDeath(line, record)
        local outcome = Add(line, record, death and death.t)
        if outcome and death and death.id then
            outcome.noteAnchor = { ref = "death:" .. death.id, at = death.t, mapID = death.mapID, death = true }
        end
        local environment, environmentalPlace = Text.EnvironmentalDeathWords(death, scope.kind == "day" and #events == 1)
        if outcome and environment then
            outcome.text, words[#words] = environment, environment
            local fields = { "id", "t", "environment", "probable", "encounterID" }
            if environmentalPlace then
                fields[#fields + 1], fields[#fields + 2], fields[#fields + 3] = "mapID", "zone", "subZone"
                outcome.placeMention = death
            end
            outcome.claims = { Text.Narrative.Claim("death.environment", "recorded-fatal-fight", death.t, environment,
                { { record = death, fields = fields } }, { death = death.id }) }
        elseif outcome and scope.kind == "day" and line == L["I died in the fight."] then
            local place = Text.Narrative.Place(death or record)
            local opening = place and Fmt(L["I died %s.##zone"], place) or L["I died."]
            local killer = #events == 1 and death and not (death.probable or death.environment or death.killerGUID)
                and Text.KillerName(death)
            if killer then
                local foe = Text.Written(killer)
                local spell = death.spell and Text.Written(death.spell)
                if spell and place then
                    opening = Fmt(L["%1$s killed me with %2$s %3$s.##zone"], foe, spell, place)
                elseif place then
                    opening = Fmt(L["%1$s killed me %2$s.##zone"], foe, place)
                elseif spell then
                    opening = Fmt(L["%1$s killed me with %2$s."], foe, spell)
                else
                    opening = Fmt(L["%s killed me."], foe)
                end
                if record ~= death then group.records[#group.records + 1] = death end
                outcome.text, words[1] = Text.Capital(opening), Text.Capital(opening)
                outcome.claims = { Text.Narrative.Claim("death.killed", "recorded-fatal-fight", death.t, outcome.text,
                    { { record = death, fields = { "id", "t", "encounterID", "name", "npcID", "spell",
                        "bare", "rank", "probable", "mapID", "zone", "subZone" } } },
                    { death = death.id, creature = death.npcID, map = death.mapID }) }
                if death.id and death.encounterID and death.mapID and death.subZone and death.subZone ~= ""
                    and not (death.instanceID or death.matchID or death.rank and death.rank ~= "normal") then
                    local again = spell and Fmt(L["I fell there again, this time to %1$s’s %2$s."], foe, spell)
                        or Fmt(L["I fell there again, this time to %s."], foe)
                    outcome.fatal = { record = death, source = outcome.claims[1].sources[1], text = again }
                end
            else
                outcome.words = function(introduced) return introduced and line or opening end
                if #events == 1 then words[1] = opening end
                if place and death and death.id and death.mapID and death.subZone and death.subZone ~= "" then
                    outcome.deathPlace = death
                end
                if #events == 1 and place and death and death.id and death.mapID
                    and death.subZone and death.subZone ~= "" and death.subZone ~= (Text.MapName(death.mapID) or death.zone)
                    and not (death.instanceID or death.matchID) then
                    local source = { record = death, fields = { "id", "t", "mapID", "subZone" } }
                    outcome.text = opening
                    outcome.plainDeath = { record = death, source = source, place = place }
                    outcome.claims = { Text.Narrative.Claim("death.died", "recorded-death-place", death.t,
                        opening, { source }, { death = death.id, map = death.mapID }) }
                end
            end
        end
        return outcome
    end
    local owner = scope.me or ns.ownGUID
    local partyTargets = {}
    local function Reunion(guid, joined)
        if joined and not reunionAt then
            aftermath, reunionAt = Fmt(L["I grouped with %s later."], Name(guid)), joined
        end
    end
    for _, w in ipairs(group.aids) do
        local c = w.row.context
        local joined = not c.grouped and Joined(w.guid, owner, group.at)
        local line = ns.Witnesses.JournalAid(w)
        if line then
            if c.substantial or joined or c.action == "kill" and c.name and (not c.grouped or #group.quests > 0) then
                local event = Add(line, w.row, c.actionAt)
                event.groupedKill = w.row.type == ns.Witnesses.AID and RoutinePartyKill(c)
                event.routineKill = ordinary and event.groupedKill
                -- A grouped kill can qualify as substantial without recording whom the foe attacked.
                event.backgroundKill = canFocus and w.row.type == ns.Witnesses.AID and BackgroundKill(c)
                if scope.kind == "day" and event.backgroundKill and ns.Witnesses.Proven(c) and c.kills == 1 then
                    PartyKill(event, fight, c, c.actionAt, w.guid, true, { record = w.row,
                        fields = { "me", "type", "context.encounter", "context.action", "context.actionAt",
                            "context.method", "context.evidence", "context.kills", "context.grouped", "context.name",
                            "context.npcID", "context.rank" } })
                    if event.partyKill then partyTargets[c.npcID] = c.name end
                end
                event.repairPartyKill = scope.forRepair and event.partyKill and true or nil
                Person(w.guid)
                actors[w.guid] = c.actionAt or c.started or fightRange.started or event.at
                Reunion(w.guid, joined)
            elseif c.grouped then
                sources[#sources + 1] = line
            end
        end
    end
    local directed = {}
    for _, fact in ipairs(fight.aids or {}) do
        local returning = fact.returned and not fact.actor
        local line, detail = JournalAid(fact, returning)
        if line then
            local joined = not fact.actor and not fact.grouped and Joined(fact.recipient, owner, group.at)
            local standout = fact.returned or fact.recipientFell or fact.substantial or joined
                or fact.action == "kill" and (not fact.grouped or #group.quests > 0)
            -- A routine personal kill normally stays in Details. It can
            -- complete the evidence for a companion's hunt in the same fight.
            if not (standout or fact.actor) and BackgroundKill(fact) and fact.name
                and partyTargets[fact.npcID] == fact.name then
                local source = OwnPartyKillSource(fight, fact)
                local event = { text = line, at = fact.at, record = fight, encounter = fightRange,
                    backgroundKill = true, partyHuntOnly = true }
                if source then PartyKill(event, fight, fact, fact.at, fact.recipient, nil, source) end
                if event.partyKill then events[#events + 1] = event end
            end
            if standout then
                local target = Name(fact.recipient)
                if returning and fact.action == "kill" then
                    Add(Fmt(L["I went back and found %s again."], target), nil, fact.at)
                end
                local event = Add(line, nil, fact.at)
                event.groupedKill = RoutinePartyKill(fact)
                event.routineKill = ordinary and not fact.actor and not fact.substantial and event.groupedKill and "owner"
                event.backgroundKill = canFocus and not (fact.actor or fact.substantial) and BackgroundKill(fact)
                event.ownerKill = event.backgroundKill or nil
                if scope.kind == "day" and event.ownerKill then
                    local source = OwnPartyKillSource(fight, fact)
                    if source then PartyKill(event, fight, fact, fact.at, fact.recipient, nil, source) end
                end
                event.repairPartyKill = scope.forRepair and event.partyKill and true or nil
                if scope.kind == "day" and ordinary and #group.quests == 0 and not fight.instanceID
                    and fight.result == "left" and fight.started and fight.ended and Real(fight)
                    and not (fact.returned or fact.recipientFell) then
                    event.localDeed = LocalDeed(fight, fact)
                end
                Person(fact.actor)
                if fact.actor then
                    local foe = fact.action == "kill" and Text.KillerName(fact)
                    if canFocus and foe and fact.actor ~= fact.recipient and type(fact.at) == "number"
                        and fightRange.started and fact.at >= fightRange.started and fact.at <= fightRange.ended then
                        directed[#directed + 1] = { event = event, foe = Text.Written(foe), target = target,
                            recipient = fact.recipient, actor = Name(fact.actor), guid = fact.actor }
                    end
                    local at = fact.at or fightRange.started
                    actors[fact.actor] = math.max(actors[fact.actor] or at, at)
                end
                Person(fact.recipient)
                if fact.recipientFell then Add(Fmt(L["%s fell during the fight."], target)) end
                Reunion(fact.recipient, joined)
            end
            if detail or not standout then sources[#sources + 1] = detail or line end
        end
    end
    local bandage = group.bandage
    if bandage and bandage.returnedToPatient and not Mentioned(group, bandage.patient) then
        Add(Fmt(L["I went back and put a bandage on %s."], Name(bandage.patient)), bandage, bandage.t)
        Person(bandage.patient)
    end
    local objective
    for _, quest in ipairs(group.quests) do
        local title = Text.Written(quest.title)
        local item, claims, itemScene
        if scope.kind == "day" then item, claims, itemScene = Text.FinalQuestItem(scope, journey, quest) end
        local event = Add(item or Fmt(L["I finished the objectives for “%s” during the fight."], title), quest, quest.t)
        objective = event
        event.objectiveCompletion = quest
        event.claims, event.itemScene = claims, itemScene
        if item then
            event.fightContext = false
            if claims[1].arguments.subzone then event.placeMention = quest end
        else
            event.words = function(introduced, later)
                if introduced then return event.text end
                local template = later and L["I finished the objectives for “%s” during another fight."]
                    or L["During a fight, I finished the objectives for “%s”."]
                return Fmt(template, title)
            end
            if #group.quests == 1 then
                objective.progress = { id = quest.questID, cycle = quest.cycle, started = fightRange.started }
                objective.afterSetup = L["I finished the quest’s objectives during the fight."]
            end
        end
    end
    table.sort(directed, function(a, b) return a.event.at < b.event.at end)
    local first, second = directed[1], directed[2]
    local pair = ns.Locale.Is("enUS") and first and second and #directed == 2
        and first.recipient == second.recipient and first.guid ~= second.guid and first.foe ~= second.foe
        and first.event.at < second.event.at
    local directed = pair and first or ordinary and directed[#directed]
    if directed then
        local opening = Fmt(L["%1$s went for %2$s. %3$s brought it down."],
            Text.Capital(directed.foe), directed.target, directed.actor)
        -- The stop has to cover the fight's start and the credited deeds.
        local lastDeed = pair and second.event or directed.event
        local function MatchesStop(seg)
            return seg and seg.kind == "stop" and fight.mapID and seg.mapID == fight.mapID
                and seg.subZone and seg.subZone ~= "" and seg.subZone == fight.subZone
                and seg.from and seg.to and seg.from <= fightRange.started and lastDeed.at < seg.to
        end
        local stop = journey and ns.Journey.At(journey, fightRange.started)
        if not MatchesStop(stop) then
            for _, candidate in ipairs(scope.stops or {}) do
                if MatchesStop(candidate.seg) then stop = candidate.seg; break end
            end
        end
        local where = MatchesStop(stop) and ns.ZoneIn(nil, Text.Written(stop.subZone), "at")
        if where then
            directed.event.openingStop = stop
            opening = Fmt(L["%1$s went for %2$s %3$s. %4$s brought it down.##zone"],
                Text.Capital(directed.foe), directed.target, where, directed.actor)
        end
        if pair then
            for _, event in ipairs(events) do
                if event.ownerKill and event.at < directed.event.at then
                    opening = where and Fmt(L["I was fighting %1$s when %2$s went for %3$s. %4$s brought it down.##zone"],
                        where, directed.foe, directed.target, directed.actor)
                        or Fmt(L["I was fighting when %1$s went for %2$s. %3$s brought it down."],
                            directed.foe, directed.target, directed.actor)
                    break
                end
            end
            local target = Text.Written(ns.Characters.Name(second.recipient) or second.target)
            opening = opening .. " " .. Fmt(L["Later, %1$s brought down %2$s when it went for %3$s."],
                second.actor, second.foe, target)
            directed.event.pair = { next = second.event, text = opening, directed = true, recipient = directed.recipient }
        else
            directed.event.opening = opening
        end
        if objective and objective.progress and lastDeed.at < objective.at and objective.at <= fightRange.ended then
            local quest = Text.Written(group.quests[1].title)
            directed.event.focus = {
                next = objective, opening = opening, fightEnded = fightRange.ended, paired = pair,
                completion = Fmt(L["I finished the objectives for “%s” during that fight."], quest),
                afterSetup = L["I finished the objectives during that fight."],
                handIn = function(place)
                    return place and Fmt(L["I finished the objectives for “%1$s” during that fight and later turned it in %2$s.##zone"],
                        quest, place) or Fmt(L["I finished the objectives for “%s” during that fight and turned it in later."], quest)
                end,
            }
        end
    end
    -- An interrupt can round out a fight with a recorded turn. Its
    -- aggregate confirms the action somewhere within that fight.
    local totals = fight.combatTotals
    if scope.kind == "day" and totals and fight.result == "left"
        and (#group.quests > 0 or (parts and parts.outcome)) then
        local spell = SpellName(totals.interruptSpellID)
        if spell then
            local line = Fmt(L["I stopped a spell with %s."], spell)
            local event = Add(line)
            event.claims = { Text.Narrative.Claim("combat.interrupted", "meter-confirmed-interrupt", group.at, line, {
                { record = fight, fields = { "started", "ended", "result", "combatTotals.meterSession",
                    "combatTotals.interruptSpellID" } },
            }) }
        end
    end
    local pullSources = #sources + 1
    if parts then
        group.records[#group.records + 1] = pull
        for _, detail in ipairs(parts.sources) do sources[#sources + 1] = detail end
    end
    if died then
        if parts and pull.outcome == "died" then
            if parts.chase then Add(parts.chase, nil, pull.t) end
            local outcome = AddDeath(parts.outcome, parts.related)
            local detail = parts.related == death and select(2, Stories.DeathWords(death))
            if outcome and outcome.claims and detail and sources[pullSources] == detail then table.remove(sources, pullSources) end
        else
            local line, detail = Stories.DeathWords(death)
            local outcome = AddDeath(line, death)
            local quest = #group.quests == 1 and group.quests[1]
            local deathAt = death and death.t or group.at
            if quest and not (objective.claims or outcome.claims) and ns.Locale.Is("enUS") and fight.result == "died"
                and not (death and death.periodicAfterKill)
                and fightRange.started and quest.t >= fightRange.started and quest.t < deathAt then
                local title = Text.Written(quest.title)
                local place = fight.subZone and fight.subZone ~= "" and ns.ZoneIn(nil, Text.Written(fight.subZone), "at")
                objective.pair = {
                    next = outcome,
                    text = place and Fmt(L["I finished the objectives for “%1$s” during a fight %2$s, but I didn’t survive it.##zone"], title, place)
                        or Fmt(L["I finished the objectives for “%s” during a fight I didn’t survive."], title),
                    afterSetup = place and Fmt(L["I finished the objectives during a fight %s, but I didn’t survive it.##zone"], place)
                        or L["I finished the objectives during a fight I didn’t survive."],
                }
            end
            if detail and not outcome.claims then sources[#sources + 1] = detail end
        end
        if death and scope.kind == "day" then
            local through = scope.to
            for _, range in ipairs(scope.chapterRanges or {}) do
                if death.t >= range.from and death.t < range.to then through = range.to; break end
            end
            local proof = ns.Quests.UnfinishedAtDeath(journey, death, through)
            if proof then
                local words = Fmt(L["I still had enemies to kill for “%s”."], Text.Written(proof.lead.title))
                local event = Add(words, nil, death.t)
                event.claims = { Text.UnfinishedQuestClaim(proof, words) }
            end
        end
    else
        local outcome, call = parts and parts.outcome, parts and parts.related
        local escaped = pull and pull.outcome == "escaped" and pull.pursuit
        if not (call or escaped) and travel and scope.travels and travel == scope.travels[1] and scope.travelCloseCall then
            call = scope.travelCloseCall
            local details
            outcome, details = ns.CloseCalls.JournalStory(call)
            for _, detail in ipairs(details) do sources[#sources + 1] = detail end
        end
        local noteLeads = call and call.description and Text.Written(call.description) ~= ""
        if noteLeads then Add(outcome, call) end
        if travel and travel.retreated then
            if escaped then
                group.records[#group.records + 1] = travel
                if travel.arrival and travel.subZone then
                    sources[#sources + 1] = Fmt(L["I reached %s after the fight."], Text.Written(travel.subZone))
                end
            else
                Add(ns.TravelStories.CombatStory(travel, pull and (pull.waves or 0) >= 2), travel, travel.t)
            end
        end
        if not noteLeads then
            local event = Add(outcome, call)
            if escaped and event and not call then event.record = pull end
        end
    end
    if aftermath and Between(reunionAt, scope) then
        local event = Add(aftermath, nil, reunionAt)
        event.encounter = false
    end
    return words, people, sources, objective, events, actors
end

function Stories.Episodes(scope, journey, add)
    for _, group in ipairs(Encounters(scope, journey)) do
        local lines, people, sources, objective, events, actors = Composition(group, scope, journey)
        if lines and #lines > 0 then
            local quest = group.quests[1]
            local title = quest and Text.Written(quest.title) or group.fight.subZone
                or (group.pull and group.pull.outcome == "escaped" and L["Getting clear"])
            local episode = { id = "fight:" .. group.fight.diaryRecordID, at = group.at, priority = 92, automatic = true,
                title = title or L["A fight"], text = table.concat(lines, " "), events = events,
                person = people[1], people = people, actors = actors, records = group.records, sources = sources,
                questProgress = objective and objective.progress }
            if quest then Text.LinkQuestOutcome(episode, journey, scope, quest) end
            add(Text.Story(episode))
        end
    end
end

local function Details(scope, _, _, summary)
    if summary then return end
    local blocks = {}
    local earlier = Text.Narrative.Earlier
    for order, fight in ipairs(scope.combatEncounters or {}) do
        local at = fight.started or fight.t or fight.ended or 0
        local actions = {}
        for i, fact in ipairs(fight.aids or {}) do
            local line, detail = JournalAid(fact)
            if line then
                actions[#actions + 1] = { text = detail or line, at = fact.at or at, order = i }
            end
        end
        if #actions > 0 then
            table.sort(actions, earlier)
            local lines = {}
            for i, action in ipairs(actions) do lines[i] = action.text end
            blocks[#blocks + 1] = { text = table.concat(lines, "\n"), at = at, order = order,
                key = fight.diaryRecordID or ("legacy-" .. order) }
        end
    end
    table.sort(blocks, earlier)
    return #blocks > 0 and blocks or nil
end

Text.RegisterLines("combat-story", { at = 68.5, outing = false, lines = Details, episodes = Stories.Episodes })

local function CastName(spellID)
    return SpellName(spellID) or Fmt(L["Spell %d"], spellID)
end

local function CastLines(fight, stamp)
    local actors = {}
    for actor, uses in pairs(fight.spellUses) do
        local title = actor == "player" and L["My casts"] or Name(actor)
        if title then actors[#actors + 1] = { key = actor, title = title, uses = uses } end
    end
    if #actors == 0 then return end
    table.sort(actors, function(a, b)
        if a.key == "player" or b.key == "player" then return a.key == "player" end
        if a.title ~= b.title then return a.title < b.title end
        return a.key < b.key
    end)

    local Format = ns.UI.Format
    local lines = { Fmt(L["%s — Casts during combat"], stamp) }
    for _, actor in ipairs(actors) do
        local totals, ranked, labels, opening = {}, {}, {}, {}
        -- Ranks usually have the same displayed name. Total by ability as
        -- it appears in the book while keeping the observed spell IDs.
        for spell, count in pairs(actor.uses.counts) do
            local label = CastName(spell)
            totals[label] = (totals[label] or 0) + count
        end
        for label in pairs(totals) do ranked[#ranked + 1] = label end
        table.sort(ranked, function(a, b)
            if totals[a] ~= totals[b] then return totals[a] > totals[b] end
            return a < b
        end)
        for i, label in ipairs(ranked) do labels[i] = Fmt(L["%1$s ×%2$d##cast count"], label, totals[label]) end
        for i, spell in ipairs(actor.uses.opening) do opening[i] = CastName(spell) end
        local title = actor.key == "player" and actor.title or Fmt(L["%s’s casts"], actor.title)
        lines[#lines + 1] = Fmt(L["%1$s — %2$s##cast list"], title, Format.List(labels))
        lines[#lines + 1] = Fmt(L["First observed casts — %s"], Format.List(opening))
    end
    if fight.spellUsesCapped then lines[#lines + 1] = L["The cast list reached its limit."] end
    return table.concat(lines, "\n")
end

local TOTAL_LABELS = {
    { "damageDone", L["Damage dealt — %s"] },
    { "damageTaken", L["Damage taken — %s"] },
    { "healing", L["Healing done — %s"] },
    { "absorbs", L["Absorbs — %s"] },
    { "interrupts", L["Interrupts — %s"] },
    { "dispels", L["Dispels — %s"] },
}

local function TotalLines(totals, stamp)
    local lines = { Fmt(L["%s — My combat totals"], stamp) }
    for _, label in ipairs(TOTAL_LABELS) do
        local value = totals[label[1]]
        if value then lines[#lines + 1] = Fmt(label[2], ns.UI.Format.Decimal(value, 0)) end
    end
    if #lines > 1 then return table.concat(lines, "\n") end
end

function Text.HasCombatDetails(fights)
    for _, fight in ipairs(fights or {}) do
        if Stories.HasDetails(fight) then return true end
    end
    return false
end

function Text.CombatDetails(fights, now)
    local blocks = {}
    for order, fight in ipairs(fights or {}) do
        if Stories.HasDetails(fight) then
            local stamp = ns.UI.Format.Clock(fight.t, true)
            if now then stamp = Fmt(L["%1$s, %2$s"], Text.Day(fight.t, now), stamp) end
            local words = fight.spellUses and CastLines(fight, stamp)
            if words then
                local claim = Text.Narrative.Claim("combat.spell-casts", "observed-cast-summary", fight.t, words, {
                    { record = fight, fields = { "t", "spellUses", "spellUsesCapped" } },
                })
                blocks[#blocks + 1] = { text = words, at = fight.t, order = 2 * order - 1,
                    key = "combat-casts:" .. (fight.diaryRecordID or order), claims = { claim } }
            end
            local totals = fight.combatTotals and TotalLines(fight.combatTotals, stamp)
            if totals then
                local claim = Text.Narrative.Claim("combat.totals", "meter-session-totals", fight.t, totals, {
                    { record = fight, fields = { "t", "ended", "combatTotals" } },
                })
                blocks[#blocks + 1] = { text = totals, at = fight.t, order = 2 * order,
                    key = "combat-totals:" .. (fight.diaryRecordID or order), claims = { claim } }
            end
        end
    end
    table.sort(blocks, Text.Narrative.Earlier)
    return blocks
end

function Text.InstanceCombatFights(kind, record, now)
    local field = kind == "run" and "visitID" or "matchID"
    local fights = Stories.Range(ns.Journey.For(record.me), record.startedAt, (record.endedAt or now) + 1)
    local matched = {}
    for _, fight in ipairs(fights) do
        if Stories.HasDetails(fight) and fight[field] == record.id then matched[#matched + 1] = fight end
    end
    return matched
end

local function SharedAid(row, guid, owner, add)
    local c = row and row.me == owner and row.context
    if not c or not c.encounter then return end
    local outgoing = row.type == "combat_aid_given"
    local incoming = (row.type == ns.Witnesses.AID or row.type == ns.Witnesses.HELPED)
        and ns.Witnesses.Proven(c)
    if not outgoing and not incoming then return end
    local fatal, at = row.type == ns.Witnesses.HELPED, row.time
    for _, encounter in ipairs(Stories.List(ns.Journey.For(owner))) do
        if encounter.diaryRecordID == c.encounter then
            fatal = fatal or encounter.result == "died"
            at = encounter.ended or at
            break
        end
    end
    local contextOnly = not (fatal or c.returned or c.recipientFell or c.substantial
        or (not c.grouped and (c.action == "kill" or Joined(guid, owner, row.time))))
    add({ kind = "combat-aid", relationship = outgoing and "aid-given" or "aid-received",
        at = at, source = row, priority = 76, contextOnly = contextOnly,
        relationshipDeed = incoming and "aid" or "shared",
        title = L["A fight"], encounterRef = "fight:" .. c.encounter, encounterAt = at,
        words = function(fact)
            local line
            if outgoing then
                line = JournalAid({ recipient = guid, action = c.action, name = c.name, rank = c.rank, grouped = c.grouped })
            else
                line = ns.Witnesses.JournalAid({ row = fact.source, guid = guid })
            end
            local consequence = fatal and L["I died in the fight."]
                or c.recipientFell and Fmt(L["%s fell during the fight."], Name(guid))
            return line, consequence
        end })
end

ns.SharedStories.Register(function(item, guid, owner, add)
    if item.row then SharedAid(item.row, guid, owner, add) end
    for _, child in ipairs(item.all or {}) do
        if child.row then SharedAid(child.row, guid, owner, add) end
    end
end)
