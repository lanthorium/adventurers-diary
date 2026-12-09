-- The diary words come from the recorded result. A cast with no confirmed
-- ending can still place an attempt without saying that the player took loot.
local _, ns = ...
local G, Text, Format = ns.Gathering, ns.UI.JourneyText, ns.UI.Format
local L, Fmt = ns.L, ns.Fmt

local SKILLS = {
    mining = {
        name = L["Mining"], success = L["You mined here."], named = L["You mined %s."],
        interrupted = L["Your mining was interrupted."], started = L["You tried to mine here."],
    },
    herbalism = {
        name = L["Herbalism"], success = L["You gathered herbs here."], named = L["You picked %s."],
        interrupted = L["You were interrupted while picking herbs."], started = L["You tried to gather herbs here."],
    },
    skinning = {
        name = L["Skinning"], success = L["You skinned a beast here."], named = L["You skinned %s."],
        interrupted = L["Your skinning was interrupted."], started = L["You tried to skin a beast here."],
    },
}

local JOURNAL_SKILLS = {
    mining = { success = L["I mined here."], named = L["I mined %s."],
        beforeFight = L["I mined %s just before the fight began."],
        finishedWhen = L["I’d just finished mining the %s when the fight began."],
        interrupted = L["I was interrupted while mining."], started = L["I tried to mine here."] },
    herbalism = { success = L["I gathered herbs here."], named = L["I picked %s."],
        beforeFight = L["I picked %s just before the fight began."],
        finishedWhen = L["I’d just finished picking %s when the fight began."],
        interrupted = L["I was interrupted while picking herbs."], started = L["I tried to gather herbs here."] },
    skinning = { success = L["I skinned a beast here."], named = L["I skinned %s."],
        beforeFight = L["I skinned %s just before the fight began."],
        finishedWhen = L["I’d just finished skinning %s when the fight began."],
        interrupted = L["I was interrupted while skinning."], started = L["I tried to skin a beast here."] },
}

local CONTEST_SPAN = 10 * 60
local CONTEST = {
    mining = {
        busy = L["You tried a vein that was already being worked.|You tried %d veins that were already being worked.##plural"],
        depleted = L["You tried a vein that had already been mined.|You tried %d veins that had already been mined.##plural"],
        repeatedBusy = L["I kept finding veins that were already being worked."],
        repeatedDepleted = L["I kept finding veins that had already been mined."],
        mixed = L["I kept finding veins that were already being worked or had already been mined."],
        seenBusy = L["I tried to mine a vein while %s was working it."],
        seenFirst = L["I tried to mine a vein %s had already mined."],
        seenAgain = L["%s got to another vein first too."],
        seenWitness = L["I saw %s mining here."],
        seenWitnessAgain = L["I saw %s mining again at another vein."],
        edit = L["I saw who mined it"],
        unknownBusy = L["One vein was already being worked."],
        unknownDepleted = L["One vein had already been mined."],
        familiar = L["I’d crossed paths with %s at the veins before."],
        earlier = L["Read the earlier mining outing"],
        witnessed = L["You saw %s mining here."],
        closing = L["A little later, I mined %s."], unnamedClosing = L["A little later, I mined a vein."],
        elsewhere = L["I mined %1$s %2$s.##zone"],
    },
    herbalism = {
        busy = L["You tried to gather a herb that was already being picked.|You tried to gather %d herbs that were already being picked.##plural"],
        depleted = L["You tried to gather a herb that had already been picked.|You tried to gather %d herbs that had already been picked.##plural"],
        repeatedBusy = L["I kept finding herbs that were already being picked."],
        repeatedDepleted = L["I kept finding herbs that had already been picked."],
        mixed = L["I kept finding herbs that were already being picked or had already been picked."],
        seenBusy = L["I tried to pick a herb while %s was gathering it."],
        seenFirst = L["I tried to pick a herb %s had already gathered."],
        seenAgain = L["%s got to another herb first too."],
        seenWitness = L["I saw %s gathering herbs here."],
        seenWitnessAgain = L["I saw %s gathering herbs again at another stop."],
        edit = L["I saw who picked it"],
        unknownBusy = L["One herb was already being picked."],
        unknownDepleted = L["One herb had already been picked."],
        familiar = L["I’d crossed paths with %s while gathering herbs before."],
        earlier = L["Read the earlier herb-gathering outing"],
        witnessed = L["You saw %s gathering herbs here."],
        closing = L["A little later, I picked %s."], unnamedClosing = L["A little later, I gathered some herbs."],
        elsewhere = L["I picked %1$s %2$s.##zone"],
    },
}

function G.Title(rec)
    if rec.skill == "loot" then return L["Loot find"] end
    return (SKILLS[rec.skill] and SKILLS[rec.skill].name) or L["Gathering"]
end

-- Use the recorded item name, or take it out of the client link.
function G.ItemName(item)
    if type(item.name) == "string" and item.name ~= "" then return Text.Written(item.name) end
    return type(item.link) == "string" and (item.link:match("|h%[(.-)%]|h") or item.link:match("^%[(.-)%]$")) or nil
end

local function ConfirmedYield(item)
    local name = G.ItemName(item)
    if name and ns.JourneyID(item.itemID) and type(item.count) == "number"
        and item.count > 0 and item.count < math.huge and item.count % 1 == 0 then return name end
end

local function Harvest(rec)
    local ordinary, notable, first = {}, {}, {}
    for _, item in ipairs(rec.yield or {}) do
        local name = G.ItemName(item)
        if name then
            local list = G.NotableYield(rec, item) and (item.first and first or notable) or ordinary
            list[#list + 1] = item.count and item.count > 1 and Fmt(L["%1$d × %2$s"], item.count, name) or name
        end
    end
    return Format.List(ordinary), Format.List(notable), Format.List(first)
end

local function HeadCount(n)
    return Text.NUMBER[n] and Text.Capital(Text.NUMBER[n]) or tostring(n)
end

local function Result(rec, journal)
    local skill = (journal and JOURNAL_SKILLS or SKILLS)[rec.skill]
    if not skill then return journal and L["I stopped to gather here."] or L["You stopped to gather here."] end
    if rec.outcome == "gathered" then
        if type(rec.subject) == "string" and rec.subject ~= "" then return Fmt(skill.named, Text.Written(rec.subject)) end
        return skill.success
    elseif rec.outcome == "interrupted" then
        return skill.interrupted
    end
    return skill.started
end

local function Danger(rec, includeContext, journal)
    local d = G.Encounter(rec)
    local lines = {}
    local afterHarvest = d.combatAfter and rec.outcome == "gathered"
    local attack = d.attacker and d.attacker ~= d.killer
        and Fmt((journal and L["%s came after me."] or L["%s came after you."]), Text.Written(d.attacker))
    if afterHarvest then
        lines[#lines + 1] = journal and L["The fight began just after I finished gathering."]
            or L["Combat began just after you gathered."]
        lines[#lines + 1] = attack
    end
    if d.killer then lines[#lines + 1] = Fmt((journal and L["%s killed me."] or L["You were killed by %s."]), Text.Written(d.killer))
    elseif d.death then lines[#lines + 1] = (not rec.encounter or d.deathInFight) and (journal and L["I died in the fight."] or L["You died in the fight."])
            or (journal and L["I died near the spot."] or L["You died near the spot."])
    elseif d.escape then lines[#lines + 1] = rec.outcome == "gathered" and (journal and L["I got away."] or L["You got away."])
            or (journal and L["I got away before I could gather anything."] or L["You got away before you could gather anything."])
    elseif d.retreat then lines[#lines + 1] = rec.leftBehind and (journal and L["I left without gathering while the fight was underway."] or L["You left without gathering while the fight was underway."])
            or (journal and L["I moved away while the fight was underway."] or L["You moved away while the fight was underway."])
    end
    if rec.leftBehind and not (d.escape or d.death or d.retreat) then
        lines[#lines + 1] = (journal and L["I left without gathering."] or L["You left the spot without gathering."])
    end
    if includeContext or G.DangerScore(rec) > 0 then
        if d.duringCombat or rec.duringCombat then lines[#lines + 1] = (journal and L["I started gathering during the fight."] or L["You started gathering during combat."]) end
        if d.duringCast then lines[#lines + 1] = (journal and L["The fight began while I was gathering."] or L["Combat began while you were gathering."]) end
        if not afterHarvest then lines[#lines + 1] = attack end
    end
    return #lines > 0 and table.concat(lines, " ") or nil
end

local function Recovery(r, journal)
    if r.death then return r.returned and (journal and L["I went back after I died."] or L["You came back after dying."]) or (journal and L["I died before I could gather anything."] or L["You died before gathering."]) end
    if r.returned and r.sameVein then return (journal and L["I went back to the same vein after the fight."] or L["You came back to the same vein after the fight."]) end
    if r.returned then return (journal and L["I went back after the fight."] or L["You came back after the fight."]) end
    if r.retreat then return (journal and L["I moved away while the fight was underway."] or L["You moved away while the fight was underway."]) end
end

local function Summary(rec, includeContext, link, omitDanger, journal)
    if rec.outcome == "witnessed" then
        local entry = G.ContestEntries(rec)[1]
        local name = entry and ns.Characters.FullName(entry.guid)
        if name and CONTEST[rec.skill] then
            return Fmt(journal and CONTEST[rec.skill].seenWitness or CONTEST[rec.skill].witnessed, Text.Written(name))
        end
        return journal and L["I marked a gathering stop here."] or L["You marked a gathering stop here."]
    end
    local ordinary, notable, first = Harvest(rec)
    if rec.skill == "loot" then
        if rec.subject and notable then
            return Fmt((journal and L["I looted %1$s from %2$s."] or L["You looted %1$s from %2$s."]), notable, Text.Written(rec.subject))
        end
        return notable and Fmt((journal and L["I looted %s."] or L["You looted %s."]), notable) or (journal and L["I found something here."] or L["You found something here."])
    end
    local lines = {}
    local recovery = G.RecoveryScore(rec) > 0 and rec.recovery
    local direct = recovery and rec.encounter and rec.encounter.t == recovery.t
        and rec.encounter.started == recovery.started
    local danger = not omitDanger and Danger(rec, includeContext or link, journal) or nil
    local call, details
    if link and link.call then
        call, details = (journal and ns.CloseCalls.JournalStory or ns.CloseCalls.StoryNote)(link.call)
    end
    local aid = link and link.aid and (journal and ns.Witnesses.JournalAid or ns.Witnesses.OutcomeAid)(link.aid)
    if recovery and (not direct or recovery.returned) then lines[#lines + 1] = Recovery(recovery, journal) end
    if link and link.after then
        lines[#lines + 1] = call
        lines[#lines + 1] = aid
    end
    local afterHarvest = rec.outcome == "gathered" and G.Encounter(rec).combatAfter
    local dangerFirst = not afterHarvest and (direct or (rec.encounter and not recovery
        and (rec.encounter.escape or rec.encounter.retreat or rec.encounter.death)))
    if dangerFirst then lines[#lines + 1] = danger end
    lines[#lines + 1] = Result(rec, journal)
    if recovery and ordinary then lines[#lines + 1] = Fmt((journal and L["I came away with %s."] or L["You brought away %s."]), ordinary) end
    if first then lines[#lines + 1] = Fmt((journal and L["It was my first recorded find of %s."] or L["Your first recorded find of %s."]), first) end
    if notable then lines[#lines + 1] = Fmt((journal and L["I found %s."] or L["You found %s."]), notable) end
    if not dangerFirst then lines[#lines + 1] = danger end
    if link and not link.after then
        lines[#lines + 1] = call
        lines[#lines + 1] = aid
    end
    return table.concat(lines, " "), details
end

function G.Summary(rec, link)
    return Summary(rec, true, link)
end

function G.Details(rec)
    local small = {}
    if rec.contests and CONTEST[rec.skill] then
        local reasons = {}
        for _, blocked in pairs(rec.contests) do
            local reason = blocked.reason
            if reason == "busy" or reason == "depleted" then reasons[reason] = (reasons[reason] or 0) + 1 end
        end
        local words = CONTEST[rec.skill]
        if reasons.busy then small[#small + 1] = ns.Plural(reasons.busy, words.busy) end
        if reasons.depleted then small[#small + 1] = ns.Plural(reasons.depleted, words.depleted) end
    end
    if rec.firstBeast then small[#small + 1] = L["It was the first of its kind in your diary."] end
    local harvest = Harvest(rec)
    if harvest and G.RecoveryScore(rec) == 0 then small[#small + 1] = Fmt(L["You brought away %s."], harvest) end
    local first = {}
    for _, item in ipairs(rec.yield or {}) do
        if item.first and not G.NotableYield(rec, item) then first[#first + 1] = G.ItemName(item) end
    end
    local discoveries = Format.List(first)
    if discoveries then small[#small + 1] = Fmt(L["Your first recorded find of %s."], discoveries) end
    if rec.early and rec.level then
        small[#small + 1] = Fmt(L["You were level %1$d in an area recommended from level %2$d."], rec.level, rec.early)
    end
    if rec.returns and rec.returns > 0 and not (rec.returns == 1 and rec.recovery and rec.recovery.returned) then
        local sameVein = rec.exactReturn and rec.skill == "mining"
        local words = sameVein and L["You came back to the same vein %s."] or L["You came back here %s."]
        small[#small + 1] = Fmt(words, Format.Times(sameVein and (rec.exactReturns or 1) or rec.returns))
    elseif rec.attempts and rec.attempts > 1 then
        small[#small + 1] = ns.Plural(rec.attempts, L["You made %d attempt.|You made %d attempts.##plural"])
    end
    if rec.outcome == "gathered" and (rec.interruptions or 0) > 0 then
        local n = rec.interruptions
        small[#small + 1] = ns.Plural(n, L["One attempt was interrupted.|%s attempts were interrupted.##plural"],
            HeadCount(n))
    end
    if (rec.activeThreat or 0) > 0 then
        local n = rec.activeThreat
        small[#small + 1] = ns.Plural(n, L["One hostile creature was nearby.|%s hostile creatures were nearby.##plural"],
            HeadCount(n))
        if (rec.highestFoe or 0) > 0 then
            small[#small + 1] = Fmt(L["The highest was level %d."], rec.highestFoe)
        end
    end
    local killer = rec.skill == "skinning" and rec.killBy and ns.Characters.FullName(rec.killBy)
    if killer then small[#small + 1] = Fmt(L["%s brought it down."], killer) end
    return #small > 0 and table.concat(small, " ") or nil
end

function G.Tip(rec, now)
    local lines = { G.Summary(rec) }
    lines[#lines + 1] = G.Details(rec)
    lines[#lines + 1] = Format.At(rec.t, now)
    return G.Title(rec), lines
end

local function IncludeOtherStops(summary, lead, records)
    local form = CONTEST[lead.skill]
    if not (form and lead.contests and lead.outcome ~= "gathered" and type(lead.t) == "number"
        and type(lead.subZone) == "string" and lead.subZone ~= "") then
        return summary
    end
    local details, places = {}, {}
    for _, rec in ipairs(records) do
        local at, name = rec.gatheredAt, rec.subject
        if rec.outcome == "gathered" and rec.skill == lead.skill and rec.mapID == lead.mapID
            and rec.subZone and rec.subZone ~= "" and rec.subZone ~= lead.subZone and not places[rec.subZone]
            and type(at) == "number" and at > lead.t and at <= lead.t + CONTEST_SPAN
            and type(name) == "string" and name ~= "" then
            local place = Text.Narrative.Place(rec)
            if place then
                places[rec.subZone] = true
                local words = Fmt(form.elsewhere, Text.Written(name), place)
                local claim = Text.Narrative.Claim("gathering.harvested", "recorded-harvest-at-stop", at, words, {
                    { record = rec, fields = { "gatheredAt", "skill", "outcome", "subject", "mapID", "subZone", "zone" } },
                })
                details[#details + 1] = { key = "harvest:" .. (rec.diaryRecordID or at), text = words, claims = { claim } }
            end
        end
    end
    if #details == 0 then return summary end
    table.insert(details, 1, { key = "summary", text = summary })
    return details
end

-- Bind the receipt fields that survive the archive's projection. The
-- live first-find marker does not change the material or its quantity.
local RECEIPT_FIELDS = { "t", "gatheredAt", "skill", "outcome", "subject", "mapID", "subZone",
    "yield.*.itemID", "yield.*.count", "yield.*.name", "yield.*.link" }

local function HarvestReceipt(record, amount)
    local words = Fmt(L["%1$s, %2$s"], Format.Clock(record.gatheredAt), Result(record, true))
    if amount then words = words .. " " .. Fmt(L["I came away with %s."], amount) end
    local claim = Text.Narrative.Claim("gathering.harvested", "recorded-harvest-receipt", record.gatheredAt, words,
        { { record = record, fields = RECEIPT_FIELDS } })
    return words, { claim }
end

local function OrdinaryYield(record)
    if record.skill ~= "loot" and record.outcome == "gathered" and type(record.gatheredAt) == "number"
        and G.RecoveryScore(record) == 0 then
        local amount, notable, first = Harvest(record)
        if not (notable or first) then return amount end
    end
end

local GROUP_RECEIPT = {
    mining = L["I came away with %1$s from mining (%2$s)."],
    herbalism = L["I came away with %1$s from gathering herbs (%2$s)."],
    skinning = L["I came away with %1$s from skinning (%2$s)."],
}

-- A timed receipt row already selects personal, confirmed harvests. A
-- combined line also needs an exact item and an uninterrupted route scene.
local function RoutineReceipt(claims, journey, owner)
    local claim = claims and claims[1]
    if not (claim and claim.form == "recorded-harvest-receipt") then return end
    local record = claim.sources[1].record
    if not (GROUP_RECEIPT[record.skill] and ns.JourneyID(record.diaryRecordID)
        and type(record.t) == "number" and record.t <= claim.at and G.DangerScore(record) == 0
        and not (record.custom or record.customOf or record.inserted or record.me and record.me ~= owner
            or record.encounter or record.recovery or record.duringCombat or record.combatAfter
            or record.exactReturn or record.leftBehind or record.interruptions and record.interruptions > 0
            or record.contests or record.harvestFight or record.killBy or record.firstBeast or record.secondary)) then return end
    local item = record.yield and #record.yield == 1 and record.yield[1]
    local name = item and ConfirmedYield(item)
    if not name then return end
    local scene = ns.Journey.At(journey, claim.at)
    if not (scene and (scene.kind == "stop" or scene.kind == "road") and scene.mapID == record.mapID) then return end
    return { record = record, scene = scene, item = item, name = name }
end

local function JoinReceipts(first, next)
    return first.scene == next.scene and first.record.diaryRecordID ~= next.record.diaryRecordID
        and first.record.skill == next.record.skill and first.record.subject == next.record.subject
        and (first.record.subZone or "") == (next.record.subZone or "")
        and first.item.itemID == next.item.itemID and first.name == next.name
        and ns.DayStart(first.record.gatheredAt) == ns.DayStart(next.record.gatheredAt)
        and next.record.gatheredAt - first.record.gatheredAt <= 5 * 60
end

local function ReceiptGroup(receipts)
    local first = receipts[1]
    local quantities, total = {}, 0
    for i, receipt in ipairs(receipts) do
        total = total + receipt.item.count
        quantities[i] = Fmt(L["%1$d at %2$s##gathering receipt quantity"], receipt.item.count,
            Format.Clock(receipt.record.gatheredAt))
    end
    local amount = Fmt(L["%1$d × %2$s"], total, first.name)
    local words = Fmt(GROUP_RECEIPT[first.record.skill], amount, Format.List(quantities))
    local claims, unit = {}, {}
    for i, receipt in ipairs(receipts) do
        local rec = receipt.record
        claims[i] = Text.Narrative.Claim("gathering.harvested", "recorded-harvest-receipt-group", rec.gatheredAt,
            words, { { record = rec, fields = RECEIPT_FIELDS } },
            { item = receipt.item.itemID, quantity = receipt.item.count }, unit)
    end
    return words, claims
end

-- Compose only adjacent timed detail rows. The route and the remaining
-- observations keep suppressed or separately narrated events from being
-- bridged by a receipt summary.
local function GroupHarvestRows(rows, story, phase, journey, owner, savedNotes, render)
    local byRow, candidates, observations = {}, {}, {}
    for _, row in ipairs(rows) do
        local receipt = row.at and RoutineReceipt(row.claims, journey, owner)
        if receipt then
            byRow[row] = receipt
            candidates[receipt.record] = true
        end
    end
    if next(candidates) == nil then return rows end

    local function Observe(at)
        if type(at) == "number" then observations[#observations + 1] = at end
    end
    for _, note in ipairs(savedNotes) do Observe(note.at) end
    for _, record in ipairs(phase.companionGathering or {}) do Observe(record.t) end
    for _, record in ipairs(phase.gathering or {}) do
        if not candidates[record] then Observe(record.gatheredAt or record.t) end
    end
    for i in ipairs(story.lines) do
        local paragraph = story.lineEvidence and story.lineEvidence[i]
        local group = story.lineGroups and story.lineGroups[i] or paragraph and paragraph.group
        if group and #group > 0 then
            for _, beat in ipairs(group) do
                if not (beat.routineActivity and beat.backgroundGathering or beat.accumulation) then
                    for _, event in ipairs(beat.events or { beat }) do Observe(event.at) end
                end
            end
        elseif story.lineBlocks and story.lineBlocks[i] then
            Observe(story.lineBlocks[i].at)
        end
    end
    table.sort(observations)

    local grouped, pending, receipts, nextObservation, firstInterruption = {}, {}, {}, 1, nil
    local function Flush()
        local summary
        if #receipts > 1 then
            local words, claims = ReceiptGroup(receipts)
            summary = render(words, claims, pending[1])
        end
        if summary then
            grouped[#grouped + 1] = summary
        else
            for _, row in ipairs(pending) do grouped[#grouped + 1] = row end
        end
        pending, receipts, firstInterruption = {}, {}, nil
    end
    for _, row in ipairs(rows) do
        local receipt, first = byRow[row], receipts[1]
        if receipt then
            local prior = pending[#pending]
            if first and (#receipts == 6 or receipt.record.t < prior.at or not JoinReceipts(first, receipt)
                or firstInterruption and firstInterruption <= row.at) then Flush() end
            if #receipts == 0 then
                -- Receipts can finish out of the order in which casts began.
                -- Walk the boundaries by completion time and include notes
                -- attached to this receipt's earlier cast.
                while observations[nextObservation] and observations[nextObservation] < row.at do
                    nextObservation = nextObservation + 1
                end
                local previous = observations[nextObservation - 1]
                firstInterruption = previous and previous >= receipt.record.t and previous or observations[nextObservation]
            end
            pending[#pending + 1], receipts[#receipts + 1] = row, receipt
        else
            Flush()
            grouped[#grouped + 1] = row
        end
    end
    Flush()
    return grouped
end

local function GatheringSummary(entry)
    local records = entry.gathering or {}
    local lead, special = entry.gatheringStory or G.Lead(records), nil
    local counts, seen = {}, {}
    for _, rec in ipairs(records) do
        if not special and G.HasNotableYield(rec) then special = rec end
        local stop = rec.site and (rec.site .. ":" .. (rec.visit or 1)) or rec
        if rec.skill and rec.outcome == "gathered" then
            if not seen[stop] then
                seen[stop] = true
                counts[rec.skill] = (counts[rec.skill] or 0) + 1
            end
        end
    end
    local summary, coveredSkill
    if lead then
        local words = Summary(lead, false, lead == entry.gatheringStory and entry.gatheringLink or nil, nil, true)
        if special and not G.HasNotableYield(lead) then
            local _, notable, first = Harvest(special)
            local finds = first and notable and Format.List({ first, notable }) or first or notable
            if special.skill == "loot" then
                words = words .. " " .. Summary(special, true, nil, nil, true)
            elseif finds then
                words = words .. " " .. Fmt(L["I also found %s while gathering."], finds)
            end
        end
        summary = IncludeOtherStops(words, lead, records)
        if lead.outcome == "gathered" or type(summary) == "table" then coveredSkill = lead.skill end
    end
    local lines = {}
    local function Stops(skill, words)
        local n = counts[skill]
        if n and skill ~= coveredSkill then lines[#lines + 1] = ns.Plural(n, words, Text.NUMBER[n] or tostring(n)) end
    end
    Stops("mining", L["I did some mining.|I mined at %s stops.##plural"])
    Stops("herbalism", L["I gathered herbs.|I gathered herbs at %s stops.##plural"])
    Stops("skinning", L["I did some skinning.|I skinned beasts at %s stops.##plural"])
    if #lines == 0 then return summary end
    local otherSkills = table.concat(lines, " ")
    if type(summary) == "table" then
        summary[#summary + 1] = { key = "other-skills", text = otherSkills }
        return summary
    end
    return summary and (summary .. " " .. otherSkills) or otherSkills
end

local function Lines(entry, _, _, _, passage)
    local summary = GatheringSummary(entry)
    if not passage or entry.kind ~= "day" then return summary end
    local rows, covered = {}, {}
    for _, record in ipairs(passage.gathering or {}) do
        local amount = OrdinaryYield(record)
        if amount then
            local words, claims = HarvestReceipt(record, amount)
            rows[#rows + 1] = { key = "receipt:" .. (record.diaryRecordID or #rows + 1), text = words, claims = claims }
            covered[record] = true
        end
    end
    if #rows == 0 then return summary end
    local keepSummary
    for _, record in ipairs(entry.gathering or {}) do
        if not covered[record] then keepSummary = true; break end
    end
    if not keepSummary then return rows end
    if type(summary) == "table" then
        for _, block in ipairs(summary) do rows[#rows + 1] = block end
    elseif summary then
        rows[#rows + 1] = { key = "summary", text = summary }
    end
    return rows
end

local function BeforeReturn(lead, records)
    local recovery, earlier = lead.recovery
    if not (lead.site and recovery.started and recovery.t) then return end
    for _, rec in ipairs(records or {}) do
        local fight = G.Encounter(rec)
        if rec.site == lead.site and rec.skill == lead.skill and rec.t < lead.t and rec.outcome ~= "gathered"
            and not (rec.custom or rec.customOf or rec.inserted)
            and fight.started == recovery.started and fight.t == recovery.t
            and (not earlier or rec.t < earlier.t) then
            earlier = rec
        end
    end
    return earlier
end

local function ReturnStory(lead, earlier, owner)
    local ordinary, notable, first = Harvest(lead)
    local finds, lines, events = {}, {}, {}
    if ordinary then finds[#finds + 1] = ordinary end
    if notable then finds[#finds + 1] = notable end
    if first then finds[#finds + 1] = first end
    local function Tell(words, record, at)
        if not words then return end
        lines[#lines + 1] = words
        local event = { at = at, text = words, record = record, series = lead }
        events[#events + 1] = event
        return event
    end
    local returnWords = Recovery(lead.recovery, true)
    if earlier then
        local fight = G.Encounter(earlier)
        local attacker = fight.attacker ~= fight.killer and Text.KillerName({ name = fight.attacker })
        local attack = attacker and Text.Capital(Fmt(L["%s came after me."], Text.Written(attacker)))
        if fight.started < earlier.t then Tell(attack, earlier, fight.started) end
        Tell(Result(earlier, true), earlier, earlier.t)
        if fight.started >= earlier.t then Tell(attack, earlier, fight.started) end
        local killer = Text.KillerName({ name = fight.killer })
        if killer then
            Tell(Fmt(L["%s killed me."], Text.Written(killer)), earlier, fight.t)
            returnWords = lead.recovery.sameVein and L["I went back to the same vein."] or L["I went back to the spot."]
        end
    end
    local returnedAt = lead.last or lead.t
    local gatheredAt = lead.gatheredAt or lead.t
    local arrival = Tell(returnWords, lead, returnedAt)
    local what = Format.List(finds)
    local harvest = Tell(what and Fmt(L["I came away with %s."], what) or Result(lead, true), lead, gatheredAt)
    local recovery = lead.recovery
    if arrival and harvest and what and recovery.sameVein and not recovery.death and returnedAt <= gatheredAt
        and #ns.JournalMemories.EncounterNotes(owner, returnedAt, gatheredAt + 1) == 0 then
        local words = Fmt(L["After the fight, I went back to the same vein and came away with %s."], what)
        local narrative, unit = Text.Narrative, {}
        arrival.pair = { next = harvest, text = words, claims = {
            narrative.Claim("gathering.returned", "recorded-return-to-vein", returnedAt, words,
                { { record = lead, fields = { "t", "last", "recovery" } } }, nil, unit),
            narrative.Claim("gathering.harvested", "recorded-harvest-on-return", gatheredAt, words,
                { { record = lead, fields = { "t", "gatheredAt", "outcome", "yield" } } }, nil, unit),
        } }
        lines[#lines - 1], lines[#lines] = words, nil
    end
    return table.concat(lines, " "), events
end

local function HarvestEncounter(rec, fights)
    local at, linked = rec.gatheredAt, rec.encounter
    if rec.outcome ~= "gathered" or type(at) ~= "number" or (rec.taps or 1) ~= 1 then return end
    local match
    for _, fight in ipairs(fights) do
        local started, ended = fight.started, fight.ended
        if ns.JourneyID(fight.diaryRecordID) and started and ended and at >= started and at <= ended then
            if rec.harvestFight == fight.diaryRecordID then
                return { id = fight.diaryRecordID, started = started, ended = ended }
            end
            if not rec.harvestFight and linked and not linked.combatAfter and linked.started == started and linked.t == ended
                and at > started and at < ended and linked.mapID and linked.mapID == fight.mapID then
                if match then return end
                match = { id = fight.diaryRecordID, started = started, ended = ended }
            end
        end
    end
    return match
end

-- A fatal fight is owned by the combat story when both captures identify
-- the same span. The harvest and the onset keep their own times.
local function FightAfterHarvest(rec, fights, scope)
    local d, at = rec.encounter, rec.gatheredAt
    if not (rec.outcome == "gathered" and d and d.combatAfter and d.deathInFight and d.mapID
        and at and d.started and d.t and at < d.started and d.started <= d.t
        and (not scope.to or d.t < scope.to)) then return end
    local fight = ns.CombatStories.MatchFatalSpan(fights, d.started, d.t, d.mapID)
    if fight then
        return { id = fight.diaryRecordID, started = d.started, ended = d.t,
            mapID = fight.mapID, subZone = fight.subZone }
    end
end

local IN_FIGHT = {
    herbalism = { L["I picked %s."], L["I picked %s during another fight."] },
    mining = { L["I mined %s."], L["I mined %s during another fight."] },
    skinning = { L["I skinned %s."], L["I skinned %s during another fight."] },
}

local function FightHarvest(rec, later)
    local skill = IN_FIGHT[rec.skill]
    local subject = type(rec.subject) == "string" and rec.subject ~= "" and Text.Written(rec.subject)
    local lines = { skill and subject and Fmt(skill[later and 2 or 1], subject)
        or L["I gathered something during the fight."] }
    local _, notable, first = Harvest(rec)
    if first then lines[#lines + 1] = Fmt(L["It was my first recorded find of %s."], first) end
    if notable then lines[#lines + 1] = Fmt(L["I found %s."], notable) end
    return table.concat(lines, " ")
end

local RUN = {
    mining = { L["I mined %s.##zone"], L["I did some mining."] },
    herbalism = { L["I gathered herbs %s.##zone"], L["I gathered herbs."] },
    skinning = { L["I did some skinning %s.##zone"], L["I did some skinning."] },
}

local NAMED_RUN = {
    mining = CONTEST.mining.elsewhere,
    herbalism = CONTEST.herbalism.elsewhere,
    skinning = L["I skinned %1$s %2$s.##zone"],
}

local function NamedRun(entry, journey, first, second)
    local from, to = first.gatheredAt, second.gatheredAt
    if not (from and to and from < to and to - from <= 90 and first.site and second.site and first.site ~= second.site
        and type(first.subject) == "string" and first.subject ~= "" and type(second.subject) == "string"
        and second.subject ~= "" and first.subject ~= second.subject)
        or first.encounter or second.encounter or first.duringCombat or second.duringCombat then return end
    local narrative = Text.Narrative
    local stop = narrative.RecordedStop(journey, first, from, second, to)
    local place = stop and narrative.Place(first)
    if not place or #ns.JournalMemories.EncounterNotes(entry.me or ns.ownGUID, from, to + 1) > 0 then return end
    local form = NAMED_RUN[first.skill]
    local firstName, secondName = Text.Written(first.subject), Text.Written(second.subject)
    local opening, standalone = Fmt(form, firstName, place), Fmt(form, secondName, place)
    local words, unit = Fmt(form, Format.List({ firstName, secondName }), place), {}
    local fields = { "gatheredAt", "skill", "outcome", "subject", "mapID", "subZone" }
    local firstSource, secondSource = { { record = first, fields = fields } }, { { record = second, fields = fields } }
    local claims = {
        narrative.Claim("gathering.harvested", "recorded-harvest-at-stop", from, words, firstSource, nil, unit),
        narrative.Claim("gathering.harvested", "recorded-harvest-at-stop", to, words, secondSource, nil, unit),
    }
    local series = "gathering-run:" .. first.diaryRecordID
    local follow = { at = to, series = series, text = standalone, record = second,
        claims = { narrative.Claim("gathering.harvested", "recorded-harvest-at-stop", to, standalone, secondSource) } }
    return words, claims, {
        { at = from, series = series, text = opening, record = first,
            claims = { narrative.Claim("gathering.harvested", "recorded-harvest-at-stop", from, opening, firstSource) },
            pair = { next = follow, text = words, claims = claims } },
        follow,
    }
end

local function Runs(e, journey)
    local groups, starts = {}, {}
    if e.kind ~= "day" then return starts end
    local dates = { sittings = ns.Sittings.List(journey) }
    for _, rec in ipairs(e.gathering or {}) do
        if RUN[rec.skill] and rec.outcome == "gathered" and ns.JourneyID(rec.diaryRecordID)
            and not (rec.custom or rec.customOf or rec.inserted) then
            -- A chapter can contain several dates at the same place. Keep
            -- a separate representative for each date's gathering.
            local day = ns.JourneyDays.DateOf(dates, rec.gatheredAt or rec.t)
            local key = day .. ":" .. rec.skill .. ":"
                .. tostring(rec.mapID) .. ":" .. (rec.subZone or rec.zone or "")
            local group = groups[key] or {}
            groups[key] = group
            if rec == e.gatheringStory or G.StoryScore(rec) > 0 then group.featured = true end
            if not group.first then group.first = rec
            elseif not group.second then group.second = rec end
        end
    end
    for _, group in pairs(groups) do
        if not group.featured then starts[group.first] = group.second or true end
    end
    return starts
end

local GATHERING_WINDOW, GATHERING_GAP = 60 * 60, 20 * 60
local RUN_TOTAL = {
    mining = L["Over the course of %1$s, I came away with %2$s from mining %3$s.##zone"],
    herbalism = L["Over the course of %1$s, I came away with %2$s from gathering herbs %3$s.##zone"],
    skinning = L["Over the course of %1$s, I collected %2$s while skinning %3$s.##zone"],
}

local function AccumulatedGathering(e, journey, add)
    if e.kind ~= "day" or not journey then return end
    local records = {}
    for _, rec in ipairs(e.gathering or {}) do
        if RUN_TOTAL[rec.skill] and rec.outcome == "gathered" and type(rec.t) == "number"
            and type(rec.gatheredAt) == "number" and rec.t <= rec.gatheredAt
            and ns.JourneyID(rec.diaryRecordID) then records[#records + 1] = rec end
    end
    table.sort(records, function(a, b)
        if a.gatheredAt ~= b.gatheredAt then return a.gatheredAt < b.gatheredAt end
        return a.diaryRecordID < b.diaryRecordID
    end)

    local function Offer(run)
        if not run or #run.records < 3 then return end
        local first, last = run.records[1], run.records[#run.records]
        local name = Text.MapName(run.zone) or first.zone
        local place = name and name ~= "" and ns.ZoneIn(run.zone, Text.Written(name), "in")
        if not place then return end
        local best
        for id, item in pairs(run.items) do
            if item.count >= 20 and item.stops >= 3 and (not best or item.count > best.count
                or item.count == best.count and id < best.id) then best = item end
        end
        local words
        if best then
            local amount = Text.Count(best.count, best.name)
            if run.missingYield then amount = Fmt(L["at least %s"], amount) end
            words = Fmt(RUN_TOTAL[first.skill], Text.Spoken(last.gatheredAt - run.first), amount, place)
        elseif run.sites >= 4 then
            words = Fmt(RUN[first.skill][1], place)
        end
        if not words then return end
        local sources = {}
        for _, record in ipairs(run.records) do
            sources[#sources + 1] = { record = record, fields = { "t", "gatheredAt", "skill", "outcome", "mapID", "zone", "site", "yield" } }
        end
        local claim = Text.Narrative.Claim("gathering.activity", "recorded-gathering-total", last.gatheredAt, words,
            sources, { from = run.first, skill = first.skill, map = run.zone,
                item = best and best.id, quantity = best and best.count })
        -- Details offers receipts in their own passages. Their timestamps and
        -- quantities support this summary at the last observation in the run.
        add(Text.Story({ id = "gathering-total:" .. first.diaryRecordID, title = G.Title(first),
            at = last.gatheredAt, priority = best and 72 + math.min(8, math.floor(best.count / 10)) or 56, mapID = run.zone,
            text = words, claims = { claim }, evidence = run.records, accumulation = run.seen }))
    end

    local current = {}
    for _, rec in ipairs(records) do
        local at, skill = rec.gatheredAt, rec.skill
        local run = current[skill]
        local zone, sitting = ns.ZoneOf(rec.mapID) or rec.mapID, ns.Sittings.At(journey, rec.t)
        local day = ns.DayStart(at)
        local ordinary = zone and sitting and at <= sitting.to and ns.DayStart(rec.t) == day
            and at - rec.t <= GATHERING_WINDOW and rec.t >= (e.from or 0)
            and not (rec.custom or rec.customOf or rec.inserted or rec.duringCombat
            or rec.encounter or rec.recovery or rec == e.gatheringStory and e.gatheringLink or G.StoryScore(rec) > 0)
        if run and (not ordinary or zone ~= run.zone or sitting ~= run.sitting or day ~= run.day
            or at - math.min(run.first, rec.t) > GATHERING_WINDOW or rec.t - run.last > GATHERING_GAP) then
            Offer(run)
            current[skill], run = nil, nil
        end
        if ordinary then
            if not run then
                run = { first = rec.t, zone = zone, sitting = sitting, day = day, records = {},
                    seen = {}, visited = {}, sites = 0, items = {} }
                current[skill] = run
            end
            if not run.seen[rec] then
                run.first, run.last, run.seen[rec] = math.min(run.first, rec.t), at, true
                run.records[#run.records + 1] = rec
                if rec.site and not run.visited[rec.site] then
                    run.visited[rec.site], run.sites = true, run.sites + 1
                end
                local counted = {}
                for _, item in ipairs(rec.yield or {}) do
                    local name = ConfirmedYield(item)
                    if name then
                        local total = run.items[item.itemID] or { id = item.itemID, name = name, count = 0, stops = 0 }
                        total.count = total.count + item.count
                        if not counted[item.itemID] then total.stops = total.stops + 1 end
                        counted[item.itemID], run.items[item.itemID] = true, total
                    end
                end
                if not next(counted) then run.missingYield = true end
            end
        end
    end
    for _, skill in ipairs({ "mining", "herbalism", "skinning" }) do Offer(current[skill]) end
end

local function HarvestIncident(rec, subject, repairing)
    local fight, skill = rec.encounter, JOURNAL_SKILLS[rec.skill]
    if not (skill and (rec.outcome == "gathered" or repairing))
        or fight and (fight.death or fight.killer or fight.deathInFight) then return end
    local attacker = fight and type(fight.attacker) == "string" and fight.attacker ~= "" and Text.Written(fight.attacker)
    if not (repairing or fight and (fight.escape or fight.combatAfter and attacker)) then return end

    local narrative, events = Text.Narrative, {}
    local function Action(at, predicate, fields, render)
        local fact = narrative.Action(at, "gathering." .. predicate, "recorded-gathering-incident",
            { record = rec, fields = fields }, render)
        fact.series = rec
        events[#events + 1] = fact
        return fact
    end
    local at = rec.gatheredAt
    local harvest
    if rec.outcome == "gathered" and type(at) == "number" then
        harvest = Action(at, "harvested", { "gatheredAt", "skill", "outcome", "subject" },
            function() return Result(rec, true) end)
    end
    if not fight or type(fight.t) ~= "number" then return repairing and harvest and events or nil end
    local onset
    if type(fight.started) == "number" and fight.started <= fight.t then
        onset = Action(fight.started, "fight-began", { "encounter.started" }, function() return L["A fight began."] end)
    end
    if harvest and onset and subject and (rec.taps or 1) == 1 and at <= fight.started and fight.combatAfter
        and not (rec.harvestFight or rec.duringCombat or fight.duringCombat or fight.duringCast) then
        narrative.Connect(harvest, onset, function() return Fmt(skill.finishedWhen, subject) end, function(words, unit)
            return narrative.Claim("gathering.fight-after-harvest", "recorded-fight-after-harvest", fight.started,
                words, { { record = rec, fields = { "encounter.combatAfter", "encounter.duringCombat",
                    "encounter.duringCast", "harvestFight", "duringCombat", "taps" } } }, nil, unit)
        end)
    end
    -- The capture names a pursuer during the fight. It does not time the
    -- first attack, so anchor it within the outcome rather than at onset.
    local pursuit = attacker and Action(fight.t, "pursued",
        { "encounter.t", "encounter.attacker" },
        function() return Fmt(L["%s came after me."], attacker) end)
    if fight.escape then
        local escaped = Action(fight.t, "escaped", { "encounter.t", "encounter.escape", "encounter.death" },
            function() return L["I got away."] end)
        if pursuit then
            narrative.Connect(pursuit, escaped, function() return Fmt(L["%s came after me, but I got away."], attacker) end)
        end
    end
    if #events > 0 then return events end
end

local function RepairingHarvest(scope, rec)
    return scope.repairSupport and scope.repairSupport[ns.History.Ref(rec)] ~= nil
end

local function Episode(e, lead, fights, add, run, journey)
    local link = lead == e.gatheringStory and e.gatheringLink or nil
    local priority = G.StoryScore(lead, link)
    local repairing = RepairingHarvest(e, lead)
    if priority == 0 and not (repairing or run
        or lead.outcome == "gathered" and lead.subject and ns.JourneyID(lead.diaryRecordID)) then return end
    local records, sources, evidence = { lead }, {}, {}
    local returned = G.StoryReturn(lead, link)
    local afterHarvest = not returned and FightAfterHarvest(lead, fights, e)
    if link and not afterHarvest then
        local used = returned and evidence or records
        if link.call then used[#used + 1] = link.call end
        if link.aid then used[#used + 1] = link.aid.row or link.aid end
    end
    local words, encounter, events, claims, incident
    local subject = type(lead.subject) == "string" and lead.subject ~= "" and Text.Written(lead.subject)
    local _, notable, first = Harvest(lead)
    if returned then
        local earlier = BeforeReturn(lead, e.gathering)
        if earlier then records[#records + 1] = earlier end
        if link then
            if link.call then sources[#sources + 1] = ns.CloseCalls.StoryNote(link.call) end
            if link.aid then sources[#sources + 1] = ns.Witnesses.OutcomeAid(link.aid) end
        end
        words, events = ReturnStory(lead, earlier, e.me or ns.ownGUID)
    else
        encounter = afterHarvest or HarvestEncounter(lead, fights)
        if not (encounter or link or notable or first or G.RecoveryScore(lead) > 0) then
            incident = HarvestIncident(lead, subject, repairing)
        end
        if afterHarvest then
            local harvest = Summary(lead, false, nil, true, true)
            local onset = L["The fight began just after I finished gathering."]
            words = harvest .. " " .. onset
            local picked = { at = lead.gatheredAt, text = harvest, record = lead, encounter = afterHarvest }
            local started = { at = afterHarvest.started, text = onset, record = lead, encounter = afterHarvest, fightContext = true }
            picked.endsScene = #ns.JournalMemories.EncounterNotes(e.me or ns.ownGUID, picked.at, started.at) > 0
            events = { picked, started }
            local skill = JOURNAL_SKILLS[lead.skill]
            if not picked.endsScene and skill and subject and (lead.taps or 1) == 1 and harvest == Result(lead, true) then
                local line = Fmt(skill.beforeFight, subject)
                local claim = Text.Narrative.Claim("gathering.harvested-before-combat", "recorded-fight-after-harvest",
                    started.at, line, { { record = lead, fields = { "gatheredAt", "skill", "outcome", "subject", "encounter" } } })
                picked.pair = { next = started, text = line, claims = { claim } }
            end
        elseif encounter then
            records, evidence = { lead }, {}
            words = FightHarvest(lead)
        elseif incident then
            events = incident
            priority = math.max(55, priority)
        elseif type(run) == "table" then
            if not (HarvestEncounter(run, fights) or FightAfterHarvest(run, fights, e)) then
                words, claims, events = NamedRun(e, journey, lead, run)
            end
            if words then
                records[#records + 1] = run
            else
                evidence = { run }
                local form = RUN[lead.skill]
                local where = Text.Narrative.Place(lead)
                words = where and Fmt(form[1], where) or form[2]
                local fields = { "gatheredAt", "skill", "outcome", "mapID", "subZone", "zone" }
                claims = { Text.Narrative.Claim("gathering.activity", "recorded-gathering-run", lead.gatheredAt or lead.t, words,
                    { { record = lead, fields = fields }, { record = run, fields = fields } }) }
            end
            priority = 50
        else
            local situation = G.Encounter(lead)
            local details
            words, details = Summary(lead, false, link,
                lead.outcome == "gathered" and not (situation.escape or situation.death), true)
            sources = details or sources
        end
    end
    local at = lead.gatheredAt or lead.t
    if encounter then priority = math.max(55, priority) end
    local condensed = not (returned or afterHarvest or incident) and lead.outcome == "gathered"
        and (encounter or not (G.Encounter(lead).escape or G.Encounter(lead).death))
    local notes = condensed and Danger(lead, true, true) or nil
    local id = ns.JourneyID(lead.diaryRecordID)
    local ordinaryGathering = condensed and not (notable or first)
    add(Text.Story({ backgroundGathering = ordinaryGathering,
        routineActivity = ordinaryGathering and not (encounter or lead.encounter or link),
        text = words, outline = incident, at = at,
        priority = math.max(priority, 32), automatic = priority > 0 or run ~= nil, claims = claims,
        title = subject or G.Title(lead), encounter = encounter, events = events, records = records, evidence = evidence, sources = sources,
        words = encounter and not afterHarvest and function(introduced, later)
            return later and not introduced and FightHarvest(lead, true) or words
        end or nil,
        extraStory = notes and id and Text.Story({ text = notes, at = lead.t, priority = 30, automatic = false,
            title = G.Title(lead), id = "gathering-context:" .. id, detail = true, evidence = { lead } }),
    }))
end

local COMPANION_SPAN, COMPANION_MINIMUM = 10 * 60, 3
local COMPANION_GATHERING = {
    mining = L["I saw %1$s mine %2$s %3$s.##zone"],
    herbalism = L["I saw %1$s gather herbs %2$s %3$s.##zone"],
    skinning = L["I saw %1$s skin carcasses %2$s %3$s.##zone"],
}

local function CompanionOreWords(group, name)
    local items, byID = {}, {}
    for _, rec in ipairs(group) do
        local item = byID[rec.itemID]
        if item then
            item.count = item.count + rec.count
        else
            item = { name = rec.name, count = rec.count, itemID = rec.itemID }
            items[#items + 1], byID[rec.itemID] = item, item
        end
    end
    table.sort(items, function(a, b) return a.count > b.count or (a.count == b.count and a.itemID < b.itemID) end)
    local names, total = {}, 0
    for _, item in ipairs(items) do
        names[#names + 1] = Text.Count(item.count, Text.Written(item.name))
        total = total + item.count
    end
    local ore = group[1]
    local place = ore.subZone and ns.ZoneIn(nil, Text.Written(ore.subZone)) or Text.Narrative.Place(ore)
    if place then
        return Fmt(L["%1$s, I saw %2$s pick up %3$s.##zone"], Text.Capital(place), name, Format.List(names)), total
    end
end

local function CompanionGathering(e, add)
    local groups, latest = {}, {}
    for _, rec in ipairs(e.companionGathering or {}) do
        if COMPANION_GATHERING[rec.skill] then
            local key = rec.guid .. ":" .. (rec.itemID and "ore" or rec.skill)
            local group = latest[key]
            local first = group and group[1]
            if not first or first.mapID ~= rec.mapID
                or rec.t - (rec.itemID and group[#group].t or first.t) > COMPANION_SPAN
                or (rec.itemID and first.subZone ~= rec.subZone) then
                group = {}
                groups[#groups + 1], latest[key] = group, group
            end
            group[#group + 1] = rec
        end
    end
    local receiptGroups = {}
    for _, group in ipairs(groups) do
        local first = group[1]
        if first.itemID and #group >= COMPANION_MINIMUM then
            local spans = ns.ListFor(receiptGroups, first.guid)
            spans[#spans + 1] = group
        end
    end
    for _, group in ipairs(groups) do
        if #group >= COMPANION_MINIMUM then
            local first, last = group[1], group[#group]
            local covered
            if not first.itemID and first.skill == "mining" then
                for _, receipts in ipairs(receiptGroups[first.guid] or {}) do
                    if receipts[1].mapID == first.mapID and receipts[1].t <= last.t
                        and first.t <= receipts[#receipts].t then
                        covered = true
                        break
                    end
                end
            end
            local name = ns.Characters.FullName(first.guid)
            local id = ns.JourneyID(first.diaryRecordID)
            if name and id then
                local storyID = "companion-gathering:" .. id
                name = Text.Written(name)
                ns.Locale.Says(name, ns.Characters.Get(first.guid).sex)
                local words, quantity
                if first.itemID then
                    words, quantity = CompanionOreWords(group, name)
                else
                    local place, count = Text.Narrative.Place(first), #group
                    local spoken = count <= 10 and Text.WORDS[count] or tostring(count)
                    local times = Text.Glue(ns.Plural(count, L["once|%s times##plural"], spoken))
                    if place then words = Fmt(COMPANION_GATHERING[first.skill], name, times, place) end
                end
                local annotated = covered and ns.JournalMemories.GetEncounterNote(e.me or ns.ownGUID, storyID)
                add(Text.Story({ text = words, title = G.Title(first), at = last.t, priority = 51, person = first.guid,
                    incidental = not quantity or quantity < 20, routineLoot = first.itemID ~= nil,
                    records = group, automatic = not covered or annotated ~= nil, id = storyID }))
            end
        end
    end
end

local function NamedCompetition(group, words, journey)
    local lines, people, named, unknown = {}, {}, {}, {}
    local prior
    local sitting = ns.Sittings.At(journey, group.first.at)
    for _, entry in ipairs(group.nodes) do
        local guid = entry.guid
        local name = guid and ns.Characters.FullName(guid)
        if name then
            local earlier = named[guid]
            if not earlier then
                named[guid] = entry
                people[#people + 1] = guid
                local line = entry.reason == "witnessed" and words.seenWitness
                    or entry.reason == "busy" and words.seenBusy or words.seenFirst
                lines[#lines + 1] = Fmt(line, Text.Written(name))
                for _, before in ipairs(G.EncountersWith(journey, guid)) do
                    if before.at < ns.DayStart(group.first.at) and before.skill == entry.skill
                        and (not sitting or before.at < sitting.from)
                        and (not prior or before.at > prior.at) then
                        prior = before
                        prior.name = name
                    end
                end
            elseif earlier ~= true then
                local witness = earlier.reason == "witnessed" or entry.reason == "witnessed"
                lines[#lines + 1] = Fmt(witness and words.seenWitnessAgain or words.seenAgain, Text.Written(name))
                named[guid] = true
            end
        elseif not unknown[entry.reason] then
            unknown[entry.reason] = true
            lines[#lines + 1] = entry.reason == "busy" and words.unknownBusy or words.unknownDepleted
        end
    end
    if prior then lines[#lines + 1] = Fmt(words.familiar, Text.Written(prior.name)) end
    if #people > 0 then return table.concat(lines, " "), people, prior end
end

local function Competition(e, journey, add)
    local representatives, attempts = {}, {}
    for _, attempt in ipairs(e.gatheringContests or {}) do
        local prior = representatives[attempt.node]
        if not prior or (attempt.guid and not prior.guid)
            or ((not not prior.guid) == (not not attempt.guid) and attempt.at < prior.at) then
            representatives[attempt.node] = attempt
        end
    end
    for _, attempt in pairs(representatives) do attempts[#attempts + 1] = attempt end
    table.sort(attempts, function(a, b)
        return a.at < b.at or (a.at == b.at and a.node < b.node)
    end)
    local groups, latest = {}, {}
    for _, attempt in ipairs(attempts) do
        local rec = attempt.rec
        if CONTEST[rec.skill] then
            local key = rec.skill .. ":" .. attempt.mapID
            local group = latest[key]
            if not group or group.first.subZone ~= attempt.subZone or attempt.at - group.first.at > CONTEST_SPAN then
                group = { first = attempt, evidence = {}, sources = {}, reasons = {}, nodes = {} }
                groups[#groups + 1], latest[key] = group, group
            end
            group.nodes[#group.nodes + 1], group.lastAt = attempt, attempt.at
            if not group.sources[rec] then
                group.sources[rec] = true
                group.evidence[#group.evidence + 1] = rec
            end
            group.reasons[attempt.reason] = true
        end
    end
    local completed = {}
    for index, group in ipairs(groups) do
        local first, reasons = group.first, group.reasons
        local rec = first.rec
        local words = CONTEST[rec.skill]
        local text, people, prior = NamedCompetition(group, words, journey)
        if text or #group.nodes >= 2 then
            local at = group.lastAt
            local id = ns.JourneyID(rec.diaryRecordID)
            local episode = {
                text = text or (reasons.busy and (reasons.depleted and words.mixed or words.repeatedBusy) or words.repeatedDepleted),
                at = at, priority = 51, title = G.Title(rec), evidence = group.evidence, people = people,
                id = id and "gathering-competition:" .. id .. ":" .. first.at or nil,
                relatedAt = prior and prior.at, relatedLabel = prior and words.earlier,
            }
            if prior then
                if not group.sources[prior.rec] then episode.evidence[#episode.evidence + 1] = prior.rec end
                local who = prior.rec.contests[prior.node].guid
                episode.relatedAvailable = function()
                    local event = G.ContestAt(prior.rec, prior.node)
                    return event and event.guid == who
                end
            end
            if people and first.subZone and first.subZone ~= "" then
                local deadline = at + CONTEST_SPAN + 1
                for sibling = index + 1, #groups do
                    local nextGroup = groups[sibling].first
                    if nextGroup.mapID == first.mapID and nextGroup.skill == first.skill and nextGroup.subZone == first.subZone then
                        deadline = math.min(deadline, nextGroup.at)
                        break
                    end
                end
                local harvest
                for _, candidate in ipairs(e.gathering or {}) do
                    local t = candidate.gatheredAt
                    if candidate.outcome == "gathered" and t and t > at and t < deadline and not completed[candidate]
                        and candidate.mapID == first.mapID and candidate.skill == first.skill and candidate.subZone == first.subZone
                        and G.StoryScore(candidate) == 0 and (not harvest or t < harvest.gatheredAt) then
                        harvest = candidate
                    end
                end
                if harvest then
                    completed[harvest] = true
                    local subject = type(harvest.subject) == "string" and harvest.subject ~= "" and Text.Written(harvest.subject)
                    local ending = subject and Fmt(words.closing, subject) or words.unnamedClosing
                    episode.events = { { at = at, text = episode.text, record = rec },
                        { at = harvest.gatheredAt, text = ending, record = harvest } }
                    episode.records = { harvest }
                    episode.text = episode.text .. " " .. episode.events[2].text
                end
            end
            add(Text.Story(episode))
        end
    end
end

function ns.UI.YourDiary.OpenGatheringEncounter(rec, node)
    local event = G.ContestAt(rec, node)
    if not event or not ns.UI.YourDiary.OpenOutingMapAt(event.at, event.mapID, event.x, event.y) then return false end
    G.Card.OpenContest(event.rec, node)
    return true
end

local function ContestActions(phase, owner, notes, list)
    if owner ~= ns.ownGUID then return end
    for _, event in ipairs(phase.gatheringContests or {}) do
        local words = CONTEST[event.skill]
        local id = ns.History.Ref(event.rec)
        if words and id then
            local key = id .. ":" .. event.node
            local clock = Format.Clock(event.at)
            local name = event.subject and Text.Written(event.subject) or G.Title(event.rec)
            list[#list + 1] = { key = "gathering-node:" .. key, at = event.at,
                text = Fmt(L["%1$s, %2$s"], clock, name),
                action = function() return ns.UI.YourDiary.OpenGatheringEncounter(event.rec, event.node) end }
            if not ns.dbReadOnly then
                local who = event.guid and ns.Characters.FullName(event.guid)
                local edit = who and Fmt(L["Change who gathered here (%s)"], Text.Written(who)) or words.edit
                list[#list + 1] = { key = "gathering-witness:" .. key, at = event.at,
                    text = Fmt(L["%1$s, %2$s"], clock, edit),
                    action = function() return G.Card.EditContest(event.rec, event.node) end }
            end
        end
    end
    for _, marker in ipairs(notes) do
        if marker.marker and G.CanReportContest(marker) and not G.ContestForMarker(marker) then
            list[#list + 1] = { key = "gathering-report:" .. marker.ref, at = marker.at,
                text = Fmt(L["%1$s, %2$s"], Format.Clock(marker.at), L["I saw someone gather here"]),
                action = function() return G.Card.OpenReport(marker) end }
        end
    end
end

local function Episodes(e, journey, add)
    CompanionGathering(e, add)
    Competition(e, journey, add)
    AccumulatedGathering(e, journey, add)
    local lead = e.gatheringStory or G.Lead(e.gathering, nil, G.StoryScore)
    local fights = journey and ns.CombatStories.List(journey) or e.combatEncounters or {}
    local runs = Runs(e, journey)
    if lead then Episode(e, lead, fights, add, runs[lead], journey) end
    for _, rec in ipairs(e.gathering or {}) do
        if rec ~= lead and (RepairingHarvest(e, rec)
            or rec.outcome == "gathered" and (runs[rec] or type(rec.subject) == "string" and rec.subject ~= ""))
            and not (rec.custom or rec.customOf or rec.inserted) then
            Episode(e, rec, fights, add, runs[rec], journey)
        end
    end
end

Text.RegisterLines("gathering", {
    at = 65, lines = Lines, outing = false, episodes = Episodes,
    detailActions = ContestActions, groupDetails = GroupHarvestRows,
})
