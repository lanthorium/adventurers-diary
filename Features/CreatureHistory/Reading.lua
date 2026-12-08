local _, ns = ...
local History, L, Fmt = ns.CreatureHistory, ns.L, ns.Fmt
local Format = ns.UI.Format

function History.LootName(link)
    return link:match("|h%[(.-)%]|h")
end

local function AddItem(items, item, count)
    if count <= 0 then return end
    local saved = items[item.link]
    if saved then
        saved.count = saved.count + count
        saved.icon = saved.icon or item.icon
    else
        items[item.link] = { link = item.link, icon = item.icon, count = count }
    end
end

local function Collect(entry, mine, party, unknown)
    local byLink, received = {}, {}
    for _, item in ipairs(entry.loot or {}) do byLink[item.link] = item end
    for _, receipt in ipairs(entry.lootReceipts or {}) do
        local item = ns.SafeGUID(receipt.recipient) and byLink[receipt.link]
        if item then
            local items = receipt.recipient == entry.me and mine or party
            AddItem(items, item, receipt.count)
            received[receipt.link] = (received[receipt.link] or 0) + receipt.count
        end
    end
    for _, item in ipairs(entry.loot or {}) do
        AddItem(unknown, item, (item.count or 1) - (received[item.link] or 0))
    end
end

local function Groups(mine, party, unknown, ownLabel, ordered)
    local groups = {}
    local function Add(key, label, byLink)
        local items = {}
        if ordered then
            for _, item in ipairs(ordered) do items[#items + 1] = byLink[item.link] end
        else
            for _, item in pairs(byLink) do items[#items + 1] = item end
            table.sort(items, function(a, b)
                local nameA, nameB = History.LootName(a.link) or a.link, History.LootName(b.link) or b.link
                if nameA ~= nameB then return nameA < nameB end
                return a.link < b.link
            end)
        end
        if #items == 0 then return end
        groups[#groups + 1] = { key = key, label = label, items = items }
    end
    Add("mine", ownLabel, mine)
    Add("party", L["Party looted"], party)
    Add("unknown", L["Recipient unknown"], unknown)
    return groups
end

function History.EncounterLoot(entry)
    local mine, party, unknown = {}, {}, {}
    Collect(entry, mine, party, unknown)
    local label = L["You looted"]
    if next(mine) and entry.me ~= ns.ownGUID then
        local name = ns.Characters.FullName(entry.me)
        label = name and Fmt(L["%s looted"], name) or L["Your other character looted"]
    end
    return Groups(mine, party, unknown, label, entry.loot)
end

function History.LootDetails(profile)
    local mine, party, unknown = {}, {}, {}
    local allCharacters
    for _, entry in ipairs(profile.encounters) do
        Collect(entry, mine, party, unknown)
        if not allCharacters and entry.me ~= ns.ownGUID then
            for _, receipt in ipairs(entry.lootReceipts or {}) do
                if receipt.recipient == entry.me then allCharacters = true; break end
            end
        end
    end
    return Groups(mine, party, unknown, allCharacters and L["Your characters looted"] or L["You looted"])
end

-- Older creature deaths lack an owner. The same recap could also leave a
-- death in the character's diary at the exact same time for the same NPC.
function History.DeathVictims(profile)
    local victims, unresolved = {}, {}
    local first, last
    for _, row in ipairs(profile.encounters) do
        if row.kind == "death" then
            local owner = History.Owner(row)
            if owner then
                victims[row] = owner
            elseif profile.npcID then
                unresolved[#unresolved + 1] = row
                first, last = first or row.time, row.time
            end
        end
    end
    if not first then return victims end

    local byTime = {}
    for _, row in ipairs(unresolved) do byTime[row.time] = {} end
    for owner in pairs(ns.history.journey) do
        for _, death in ipairs(ns.Deaths.History(owner, first, last + 1)) do
            local match = byTime[death.t]
            if match and death.npcID == profile.npcID then
                if match.owner and match.owner ~= owner then match.ambiguous = true end
                match.owner = owner
            end
        end
    end
    for _, row in ipairs(unresolved) do
        local match = byTime[row.time]
        if not match.ambiguous then victims[row] = match.owner end
    end
    return victims
end

function History.DeathOutcome(victim)
    if victim and victim == ns.ownGUID then return L["Killed you"] end
    local own = victim and ns.OwnCharacters()[victim]
    local name = victim and (ns.Characters.FullName(victim) or (own and ns.JoinName(own.first, own.surname)))
    return name and Fmt(L["Killed %s##creature victim"], name) or L["Killed someone (name unknown)"]
end

local function Place(row)
    if row.subZone and row.subZone ~= "" and row.subZone ~= row.zone then return nil, row.subZone, "at" end
    local zone = row.zone or (row.mapID and ns.MapName(row.mapID))
    if zone and zone ~= "" then return row.mapID, zone, "in" end
end

local function SamePlace(a, b)
    local mapA, nameA = Place(a)
    local mapB, nameB = Place(b)
    return nameA and nameA == nameB and (not mapA or not mapB or mapA == mapB)
        and (not a.mapID or not b.mapID or a.mapID == b.mapID)
        and (not a.zone or not b.zone or a.zone == b.zone)
end

local Placed = ns.UI.RelationshipStory.PlaceWords(function(L)
    return {
        death = L["It slew me %s.##zone"],
        typeDeath = L["One slew me %s.##zone"],
        kill = L["I brought it down %s.##zone"],
        typeKill = L["I brought one down %s.##zone"],
        fight = L["I fought it %s.##zone"],
        myFind = L["I came away with %1$s %2$s.##zone"],
    }
end)

local function DeathNote(death, victory, typeSubject)
    local map, zone = Place(death)
    local placed = typeSubject and Placed.typeDeath or Placed.death
    local plain = typeSubject and L["One slew me."] or L["It slew me."]
    local line = zone and Fmt(placed.text, ns.ZoneIn(map, zone, nil, placed.english)) or plain
    if not victory then return line end
    local days = Format.DaysBack(death.time, victory.time)
    if days == 0 then return line .. " " .. L["Later that day I fought there again and won."] end
    if days == 1 then return line .. " " .. L["The next day I fought there again and won."] end
    return line .. " " .. L["I fought there again and won."]
end

local function FightNote(row, typeSubject)
    local map, zone, role = Place(row)
    if row.kind == "kill" then
        local placed = typeSubject and Placed.typeKill or Placed.kill
        return zone and Fmt(placed.text, ns.ZoneIn(map, zone, role, placed.english))
            or (typeSubject and L["I brought one down."] or L["I brought it down."])
    end
    return zone and Fmt(Placed.fight.text, ns.ZoneIn(map, zone, role, Placed.fight.english)) or L["I fought it."]
end

local function LootWords(row, receipt, item, forTooltip)
    if receipt.recipient == row.me then
        if forTooltip then
            local map, place, role = Place(row)
            return place and Fmt(Placed.myFind.text, item, ns.ZoneIn(map, place, role, Placed.myFind.english))
                or Fmt(L["I came away with %s."], item)
        end
        return Fmt(receipt.quest and L["I picked up %s for a quest."] or L["I picked up %s."], item)
    end
    local name = ns.Characters.FullName(receipt.recipient)
    return name and Fmt(L["%1$s came away with %2$s."], name, item)
        or Fmt(L["A party member came away with %s."], item)
end

local function LootNote(row, forTooltip)
    local mine, party
    for _, receipt in ipairs(row.lootReceipts or {}) do
        -- A quest flag on a drop supplies neither a named undertaking nor a turning point.
        if (not forTooltip and receipt.quest) or (ns.Timeline.Quality(receipt.link) or 0) >= 3 then
            local item = ns.SafeGUID(receipt.recipient) and History.LootName(receipt.link)
            if item and receipt.recipient == row.me then
                mine = mine or LootWords(row, receipt, item, forTooltip)
                if forTooltip then return mine end
            elseif item and not party then
                party = LootWords(row, receipt, item, forTooltip)
            end
        end
        if mine and party then return mine .. " " .. party end
    end
    return mine or party
end

local function Later(row, prior)
    if not prior then return true end
    local at, before = row.time or row.t, prior.time or prior.t
    if at ~= before then return at > before end
    return (row.diaryRecordID or 0) > (prior.diaryRecordID or 0)
end

local NOTEWORTHY_RANK = { rare = true, rareelite = true, worldboss = true, boss = true }

function History.FieldNote(profile, owner, victims, checkpoint, forTooltip)
    if not owner then return end
    local encounters = profile.encounters
    local typeSubject = forTooltip and profile.npcID ~= nil
    victims = victims or History.DeathVictims(profile)
    local death, kill, fight, find, loot
    for i = #encounters, 1, -1 do
        if checkpoint then checkpoint() end
        local row = encounters[i]
        if victims[row] == owner and Later(row, death) then death = row end
        if row.me == owner then
            if row.lootReceipts and Later(row, loot) then
                local words = LootNote(row, forTooltip)
                if words then find, loot = words, row end
            end
            if row.kind == "kill" and row.personal and Later(row, kill) then kill = row end
            -- A dungeon pull describes the group's result. Outdoors, an attempt comes from an observed fight.
            if row.kind == "attempt" and not row.visitID and Later(row, fight) then fight = row end
        end
    end

    if death then
        local victory
        for i = #encounters, 1, -1 do
            if checkpoint then checkpoint() end
            local row = encounters[i]
            if row.time > death.time and row.me == owner and row.kind == "kill" and row.personal
                and (not victory or Later(victory, row)) and SamePlace(death, row) then
                victory = row
            end
        end
        if victory then return DeathNote(death, victory, typeSubject) end
    end
    if find then return find end
    if death then return DeathNote(death, nil, typeSubject) end
    if forTooltip and not (kill and NOTEWORTHY_RANK[profile.rank]) then return end
    if kill or fight then return FightNote(kill or fight, typeSubject) end
end

local function NPCMemory(journey, visits, checkpoint)
    local best, text, isPattern
    local function Offer(at, line, pattern)
        if line and (not best or pattern and not isPattern
            or pattern == isPattern and (at > best or at == best and line < text)) then
            best, text, isPattern = at, line, pattern
        end
    end
    for kind, records in pairs(visits) do
        local latest
        for _, record in pairs(records) do
            if checkpoint then checkpoint() end
            if not latest or record.t > latest.t
                or (record.t == latest.t and (record.diaryRecordID or 0) < (latest.diaryRecordID or 0)) then latest = record end
        end
        local recurring = ns.SharedStories.Recurrence(journey, records, checkpoint)
        if kind == "merchantVisit" then
            Offer(latest.t, recurring and L["I’ve stopped to look over wares more than once."] or L["I looked over their wares."],
                recurring ~= nil)
        elseif kind == "trainerVisit" then
            Offer(latest.t, recurring and L["I’ve spoken about training more than once."] or L["I spoke with them about training."],
                recurring ~= nil)
        elseif recurring then
            Offer(latest.t, L["I’ve listened to quest offers more than once."], true)
        elseif latest.title and latest.title ~= "" then
            Offer(latest.t, Fmt(L["I heard about “%s” from them."], ns.UI.JourneyText.Written(latest.title)), false)
        end
    end
    return text
end

local function InEncounter(row, id)
    local visit = row.visitID and ns.history.instances[row.visitID]
    if not visit or type(row.encounter) ~= "string" then return false end
    local visitID, index = row.encounter:match("^(%d+):(%d+)$")
    local pull = tonumber(visitID) == visit.id and visit.pulls and visit.pulls[tonumber(index)]
    local boss = pull and History.Boss(visit, pull)
    return boss and boss.key == id
end

-- A tooltip reader gets detached lines. Live receipts take precedence over
-- archived copies, including older aliases of a reconciled corpse.
function History.Memory(owner, subject, checkpoint)
    if not (ns.history and not ns.dbReadOnly and ns.SafeGUID(owner) and subject and subject.kind == "creature") then
        return {}, true
    end
    local id = subject.id
    local profile, journey = History.Get(id), ns.Journey.For(owner)
    local encounters, visits, skip, aliases = {}, {}, {}, {}
    local tame, hunt, huntNote
    local function Admit(record, domain)
        local ref = ns.History.Ref(record, domain)
        if ref then
            skip[ref] = true
            if ns.History.IsErased(owner, ref) then return end
        end
        return not (record.hidden or record.custom or record.customOf or record.inserted)
    end
    local function Encounter(row)
        encounters[#encounters + 1] = row
        for _, merged in ipairs(row.mergedRecordIDs or {}) do
            local ref = ("r:%.0f"):format(merged)
            skip[ref], aliases[ref] = true, true
        end
    end
    local function Service(record)
        local kind = record.kind
        if record.npcID ~= id or type(record.t) ~= "number"
            or (kind ~= "dialogue" and kind ~= "merchantVisit" and kind ~= "trainerVisit") then return end
        if kind == "dialogue" and (not record.title or not ns.JourneyID(record.questID)) then return end
        local key = kind == "dialogue" and record.questID or record.t
        local records = visits[kind] or {}
        visits[kind] = records
        local prior = records[key]
        if not prior or record.t < prior.t then records[key] = record end
    end
    local function Milestone(record, domain)
        if record.npcID ~= id or type(record.t) ~= "number" then return end
        if domain == "tames" then
            if Later(record, tame) then tame = record end
        elseif Later(record, hunt) then
            local words = ns.Hunts.CreatureMemory(journey, record)
            if words then hunt, huntNote = record, words end
        end
    end
    for _, row in ipairs(profile and profile.encounters or {}) do
        if checkpoint then checkpoint() end
        if History.Owner(row) == owner and (type(id) == "number" or profile.key == id or InEncounter(row, id))
            and Admit(row, "creatures") then Encounter(row) end
    end
    for _, record in ipairs(journey and ns.Journey.ChapterEvidence(journey) or {}) do
        if checkpoint then checkpoint() end
        if record.npcID == id and (not record.me or record.me == owner) and Admit(record, "chapterEvidence") then
            Service(record)
        end
    end
    if type(id) == "number" then
        for _, domain in ipairs({ "tames", "hunts" }) do
            local records = ns.Journey.List(journey, domain)
            for i = #records, 1, -1 do
                if checkpoint then checkpoint() end
                local record = records[i]
                if record.npcID == id and (not record.me or record.me == owner) and Admit(record, domain) then
                    Milestone(record, domain)
                end
            end
        end
    end
    local complete = true
    local function Archived(key, domains)
        local archived, available = ns.History.RetainedSubject(owner, { kind = "creature", id = key },
            { domains = domains, skip = skip, checkpoint = checkpoint })
        complete = complete and available
        for _, row in ipairs(archived) do
            if checkpoint then checkpoint() end
            if not skip[row.ref] then
                skip[row.ref] = true
                if row.domain == "creatures" then
                    Encounter(row.record)
                elseif row.domain == "chapterEvidence" then
                    Service(row.record)
                else
                    Milestone(row.record, row.domain)
                end
            end
        end
    end
    Archived(id, { creatures = true, chapterEvidence = true, tames = true, hunts = true })
    if type(id) == "number" then
        for _, key in ipairs(History.EncounterAliases(id)) do Archived(key, { creatures = true }) end
    end
    local kept, victims = 0, {}
    for i, row in ipairs(encounters) do
        if checkpoint then checkpoint() end
        if not aliases[ns.History.Ref(row, "creatures")] then
            kept = kept + 1
            encounters[kept] = encounters[i]
            if row.kind == "death" then victims[row] = owner end
        end
    end
    for i = kept + 1, #encounters do encounters[i] = nil end
    if tame then return { ns.Hunter.CreatureMemory(tame) }, complete end
    local note = History.FieldNote({ encounters = encounters, rank = profile and profile.rank,
        npcID = type(id) == "number" and id or nil }, owner, victims, checkpoint, true)
    return { note or huntNote or NPCMemory(journey, visits, checkpoint) }, complete
end

ns.SubjectMemory.Register("creature", History.Memory)
