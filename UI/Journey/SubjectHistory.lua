-- Related memories and requested readings share the same exact history
-- references. Opening a subject never writes a manuscript.
local _, ns = ...
local Diary, L, Fmt = ns.UI.YourDiary, ns.L, ns.Fmt
local Subject = {}
Diary.SubjectHistory = Subject

local PAGE = 80
local LABELS = {
    person = L["People"], item = L["Items"], itemCopy = L["Item copies"], quest = L["Quests"],
    place = L["Places"], profession = L["Professions"], companion = L["Companions"],
    creature = L["Creatures"], instance = L["Dungeons and raids"], activity = L["Activities"],
    recipe = L["Recipes"], faction = L["Factions"],
    memoir = L["Memoir"],
}
local ACTIVITY = {
    route = L["Travel"], visits = L["Dungeons and raids"], matches = L["Battlegrounds"],
    questEpisodes = L["Quests"], workmanship = L["Crafting and supplies"],
    gathering = L["Gathering"], upgrades = L["Equipment"], tames = L["Companions"],
    interactions = L["People"], notes = L["Your notes"], encounterNotes = L["Your notes"],
    creatures = L["Creatures"], levels = L["Levelling"], deaths = L["Deaths"], deathHistory = L["Deaths"],
    chapterEvidence = L["Earlier pages"], skillCaps = L["Profession ranks"], skillTraining = L["Training"],
    ownRares = L["Rare creatures"], duels = L["Duels"], sessions = L["People"],
    combatEncounters = L["Fights"], campfires = L["Campfires"], travels = L["Travel"],
    resurrections = L["Resurrections"], reputationChanges = L["Reputation"],
    dayMemories = L["Your notes"], outingMemories = L["Your notes"], itemNotes = L["Your notes"],
    gearHistory = L["Observed equipment"],
}
local NOTES = { notes = true, encounterNotes = true, dayMemories = true, outingMemories = true, itemNotes = true }
local QUEST = {
    accepted = L["I took on “%s”."],
    objectivesMet = L["I finished the objectives for “%s”."],
    turnedIn = L["I turned in “%s”."],
}
local NOTE_FIELDS = { "text", "note", "nextNote" }

local function Word(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value or nil
end

function Subject.Key(subject)
    if type(subject) ~= "table" or not LABELS[subject.kind] then return end
    if subject.kind == "memoir" then return ns.SafeGUID(subject.id) and "memoir" or nil end
    return ns.History.SubjectKey(subject)
end

local function Query(owner, subject, options)
    if subject.kind == "memoir" then
        if subject.id ~= owner then return end
        options.memoir = true
    else
        options.subject = subject
    end
    options.checkpoint = false
    return ns.History.Query(owner, options)
end

local function Member(row, subject)
    for _, item in ipairs(row.subjects or {}) do
        if item.kind == subject.kind and item.id == subject.id
            and (subject.cycle == nil or subject.cycle == item.cycle)
            and (subject.subZone == nil or subject.subZone == item.subZone) then return item end
    end
    return false
end

local function ItemName(record)
    local link = Word(record.link or record.item)
    return link and link:match("|h%[(.-)%]|h") or Word(record.name or record.itemName or record.recipeName)
end

function Subject.ActivityLabel(domain)
    local feature = ns.Journey.LISTS[domain]
    return ACTIVITY[domain] or feature and feature.historyLabel
end

local function SubjectName(subject, record)
    if subject.kind == "memoir" then return LABELS.memoir end
    if subject.kind == "person" then return ns.Characters.FullName(subject.id) end
    if subject.kind == "place" then
        return Word(subject.subZone) or ns.MapName(subject.id) or Word(subject.label)
            or record and Word(record.zone or record.subZone)
    end
    if subject.kind == "activity" then
        return Subject.ActivityLabel(subject.id)
    end
    if subject.kind == "instance" then
        return Word(subject.label) or ns.Dungeons.Name(subject.id) or record and Word(record.name)
    end
    if record then
        if subject.kind == "quest" then return Word(record.title) or Word(subject.label) end
        if subject.kind == "item" or subject.kind == "itemCopy" then return Word(subject.label) or ItemName(record) end
        if subject.kind == "profession" then
            return Word(record.profession or record.skillName) or Word(subject.label)
                or record.skillLine and Word(record.name)
        end
        if subject.kind == "companion" then
            return Word(record.name or record.beast or record.family) or Word(subject.label)
        end
        if subject.kind == "creature" then return Word(subject.label) or Word(record.beast or record.name) end
        if subject.kind == "recipe" then return Word(subject.label) or ItemName(record) end
        if subject.kind == "faction" then return Word(subject.label) or Word(record.faction or record.title) end
    end
    return Word(subject.label)
end

local function FoundPlace(record)
    return Word(record.subZone) or Word(record.zone)
        or record.mapID and ns.MapName(record.mapID)
end

local function Mention(row)
    for _, person in ipairs(row.subjects or {}) do
        if person.kind == "person" and person.id ~= row.owner then
            local name = ns.Characters.FullName(person.id)
            if name then return name, person.id end
        end
    end
end

local function SubjectLabel(row, kind)
    for _, subject in ipairs(row.subjects or {}) do
        if subject.kind == kind and Word(subject.label) then return subject.label end
    end
end

local function ItemDirection(lines, subject)
    for _, line in ipairs(type(lines) == "table" and lines or {}) do
        local item = line.itemID or (Word(line.link) and tonumber(line.link:match("|Hitem:(%d+)")))
        if subject.kind == "item" and item == subject.id
            or subject.kind == "itemCopy" and line.itemGUID == subject.id then return line end
    end
end

local function DistinctAttempt(earlier, through, later)
    return ns.JourneyID(later.id) and earlier.id == later.id and earlier.name == later.name
        and type(earlier.start) == "number" and type(earlier.stop) == "number" and earlier.start < earlier.stop
        and type(later.start) == "number" and type(later.stop) == "number"
        and through <= later.start and later.start < later.stop
end

local function MemoirVisit(row, record, name, cutoff)
    local Text = ns.UI.JourneyText
    local opening = Fmt(L["I went to %s."], name)
    local paragraph = { { text = opening, claims = { Text.Narrative.Claim(
        "instance.visited", "recorded-instance-entry", row.at, opening, {
            { ref = row.ref, fields = { "id", "name", "instanceID", "startedAt" } },
        }, { visit = record.id, instance = record.instanceID }) } } }
    local prior, turns = {}, {}
    for _, pull in ipairs(record.pulls or {}) do
        local outcome, foe = ns.Instances.PullOutcome(pull), Word(pull.name)
        local previous = pull.id and prior[pull.id]
        if not pull.secret and pull.id and foe and (not cutoff or type(pull.stop) == "number" and pull.stop < cutoff)
            and (outcome == "failure" or outcome == "success") then
            local separate = previous and DistinctAttempt(previous.pull, previous.through, pull)
            local same = previous and previous.outcome == outcome and previous.pull.name == pull.name
            if same and not (outcome == "failure" and separate) then
                -- Overlapping receipts are not an extra attempt. Their
                -- latest end still constrains the next distinct attempt.
                if type(pull.stop) == "number" and previous.through then
                    previous.through = math.max(previous.through, pull.stop)
                end
            elseif same and previous == turns[#turns] then
                previous.failures[#previous.failures + 1] = pull
                previous.pull, previous.through = pull, pull.stop
            else
                local retry = outcome == "success" and separate and previous.outcome == "failure"
                local turn = { pull = pull, foe = foe, outcome = outcome, through = pull.stop,
                    earlier = retry and previous.pull or nil, failures = outcome == "failure" and { pull } or nil }
                turns[#turns + 1], prior[pull.id] = turn, turn
            end
        end
    end
    for _, turn in ipairs(turns) do
        paragraph[#paragraph + 1] = { write = function()
            local count = turn.failures and #turn.failures or 0
            local words
            if count > 1 then
                words = Text.Capital(ns.Plural(count,
                    L["One attempt against %2$s ended in defeat.|%1$s attempts against %2$s ended in defeat.##plural"],
                    Text.RunSaid(count), turn.foe))
            else
                local template = turn.earlier and L["A later attempt against %s succeeded."]
                    or turn.outcome == "failure" and L["The encounter with %s ended in defeat."]
                    or L["The encounter with %s ended in victory."]
                words = Fmt(template, turn.foe)
            end
            local claims, unit = {}, (turn.earlier or count > 1) and {} or nil
            local function Add(attempt, outcome, form)
                local claim = Text.EncounterClaim(record, attempt, outcome, words, form, unit)
                if claim then
                    claim.sources[1].ref = row.ref
                    claims[#claims + 1] = claim
                end
            end
            if turn.earlier then Add(turn.earlier, "failure", "recorded-prior-attempt") end
            if turn.failures then
                for _, attempt in ipairs(turn.failures) do Add(attempt, "failure", "recorded-encounter-outcome") end
            else
                Add(turn.pull, turn.outcome, turn.earlier and "recorded-later-attempt" or "recorded-encounter-outcome")
            end
            return words, claims
        end }
    end
    return paragraph
end

local function SubjectWords(row, subject, cutoff, priorForm)
    local raw = row.record
    if type(raw) ~= "table" then return end
    local record = raw.custom and ns.Custom.Read(raw) or not raw.custom and raw
    if not record then return end
    local domain, kind = row.domain, row.kind
    local feature = ns.Journey.LISTS[domain]
    if feature and feature.historyWords then
        local words, person, claims = feature.historyWords(record, row)
        return words, nil, person, nil, nil, claims
    end
    local function Evidence(words, predicate, form, fields, arguments)
        return ns.UI.JourneyText.Narrative.Claim(predicate, form, row.at, words,
            { { ref = row.ref, fields = fields } }, arguments)
    end
    local function Claim(words, predicate, form, fields, arguments, person)
        return words, nil, person, nil, nil, { Evidence(words, predicate, form, fields, arguments) }
    end
    if NOTES[domain] then
        return Word(record.note or record.text or record.nextNote), true
    elseif domain == "questEpisodes" then
        local title, form = Word(record.title), QUEST[record.state]
        if title and form then
            local predicates = { accepted = "quest.accepted", objectivesMet = "quest.objectives-met", turnedIn = "quest.turned-in" }
            return Claim(Fmt(form, title), predicates[record.state], "recorded-quest-state",
                { "t", "questID", "cycle", "state", "title" }, { quest = record.questID, cycle = record.cycle })
        end
    elseif domain == "workmanship" then
        local item = ItemName(record)
        if item and kind == "craft" then
            if priorForm ~= "crafted" and record.itemGUID and type(record.wear) == "table"
                and type(record.wear.t) == "number" and record.wear.t > row.at
                and (not cutoff or record.wear.t < cutoff) then
                if priorForm ~= "crafted-and-worn" and ns.DayStart(record.wear.t) ~= ns.DayStart(row.at) then
                    return {
                        { write = function()
                            local words = Fmt(L["I made %s."], item)
                            return words, { Evidence(words, "item.crafted", "crafted-copy-origin",
                                { "kind", "t", "name", "link", "itemID", "itemGUID" },
                                { item = record.itemGUID, itemType = record.itemID }) }
                        end },
                        { write = function()
                            local words = Fmt(L["I wore it on %s."], ns.UI.Format.DayMonth(record.wear.t, row.at))
                            return words, { ns.UI.JourneyText.Narrative.Claim(
                                "item.worn", "recorded-wear-of-crafted-copy", record.wear.t, words, {
                                    { ref = row.ref, fields = { "itemGUID", "wear.t" } },
                                }, { item = record.itemGUID }) }
                        end },
                    }, nil, nil, "crafted-and-worn-dated", item
                end
                return Fmt(L["I made %s and put it on later."], item), nil, nil, "crafted-and-worn", item
            end
            if subject.kind == "memoir" and feature and feature.memoirAmount
                and ns.JourneyID(record.quantity) and (record.quantity > 1 or not record.itemGUID) then
                local goods = record.quantity == 1 and feature.craftGoods(item, 1) or feature.memoirAmount(record, item)
                return Claim(Fmt(L["I made %s."], goods), "item.crafted", "recorded-craft-batch",
                    { "t", "kind", "itemID", "itemGUID", "item", "link", "name", "itemName", "recipeName", "quantity" },
                    { itemType = record.itemID, quantity = record.quantity })
            end
            return Fmt(L["I made %s."], item), nil, nil, "crafted", item
        end
        if item and kind == "fish" then return Claim(Fmt(L["I caught %s."], item), "item.caught", "recorded-catch",
            { "t", "kind", "itemID", "item", "link", "name", "itemName", "recipeName" }, { itemType = record.itemID }) end
        if item and kind == "enchant" then return Claim(Fmt(L["I enchanted %s."], item), "item.enchanted", "recorded-enchantment",
            { "t", "kind", "itemID", "item", "link", "name", "itemName", "recipeName" }, { itemType = record.itemID }) end
        if kind == "learn" then
            local recipe = Word(record.recipeName) or Word(record.name) or item
            local output = ns.JourneyID(record.outputItemID)
            local product
            if output then
                local link = Word(record.link)
                local _, linkedID = ns.UI.JourneyText.ItemLinks.Payload(link)
                if linkedID == output then product = link:match("|h%[(.-)%]|h") end
                if not product and record.itemID == output then product = Word(record.itemName) end
            end
            if output and not product and C_Item and C_Item.GetItemNameByID then
                local ok, name = pcall(C_Item.GetItemNameByID, output)
                if ok then product = Word(name) end
            end
            if product and feature and feature.craftGoods then product = feature.craftGoods(product, 1) end
            local words = product and Fmt(L["I learnt how to make %s."], product)
                or recipe and Fmt(L["I learned the recipe “%s”."], recipe)
            if words then
                return Claim(words, "recipe.learned", "recorded-recipe-learning",
                    { "t", "kind", "recipeID", "itemID", "item", "link", "name", "itemName", "recipeName", "outputItemID" },
                    { recipe = record.recipeID, itemType = product and output or nil })
            end
        end
    elseif domain == "upgrades" then
        local item = ItemName(record)
        if item then return Claim(Fmt(L["I put on %s."], item), "item.worn", "recorded-equipment-change",
            { "t", "itemID", "itemGUID", "item", "link", "name", "itemName", "recipeName" }, { itemType = record.itemID }) end
    elseif domain == "gathering" and record.outcome == "gathered" then
        local name = Word(record.subject)
        local words
        if record.skill == "mining" then
            words = name and Fmt(L["I mined %s."], name) or L["I did some mining."]
        elseif record.skill == "herbalism" then
            words = name and Fmt(L["I picked %s."], name) or L["I gathered herbs."]
        elseif record.skill == "skinning" then
            words = name and Fmt(L["I skinned %s."], name) or L["I did some skinning."]
        end
        if words then
            return Claim(words, "gathering.harvested", "recorded-gathering-outcome",
                { "t", "gatheredAt", "skill", "outcome", "subject" }, { skill = record.skill, target = name })
        end
    elseif domain == "skillTraining" or domain == "skillCaps" then
        local skill = Word(record.name)
        if skill and domain == "skillTraining" and type(record.limit) == "number" then
            return Claim(Fmt(L["My %1$s training raised its limit to %2$d."], skill, record.limit),
                "profession.trained", "recorded-training-limit", { "t", "name", "skillLine", "limit" },
                { skill = record.skillLine, limit = record.limit })
        end
        if skill and domain == "skillCaps" and type(record.rank) == "number" then
            return Claim(Fmt(L["I reached my %1$s limit of %2$d."], skill, record.rank),
                "profession.limit-reached", "recorded-profession-cap", { "t", "name", "skillLine", "rank" },
                { skill = record.skillLine, rank = record.rank })
        end
    elseif domain == "tames" then
        local beast, name = Word(record.beast or record.family), Word(record.name)
        if beast or name then
            local written = ns.UI.JourneyText.Written
            local sentence = beast and Fmt(L["I tamed %s."], written(beast)) or L["I tamed a new pet."]
            local claims = { Evidence(sentence, "companion.tamed", "recorded-taming",
                { "t", "npcID", "beast", "family" }, { species = record.npcID }) }
            if name then
                local words = Fmt(L["I came to know it as %s."], written(name))
                claims[#claims + 1] = Evidence(words, "companion.named", "recorded-pet-name", { "t", "name" })
                sentence = sentence .. " " .. words
            end
            return sentence, nil, nil, nil, nil, claims
        end
    elseif domain == "route" then
        if kind == "flight" or kind == "boat" then
            local destination = record.mapID2 and ns.MapName(record.mapID2)
            if destination then
                return Claim(Fmt(kind == "flight" and L["I flew to %s."] or L["I took a boat to %s."], destination),
                    "route.travelled", "recorded-transport", { "from", "to", "kind", "mapID2" },
                    { destination = record.mapID2, transport = kind })
            end
        elseif kind == "stop" then
            local place = FoundPlace(record)
            if place then return Claim(Fmt(L["I visited %s."], place), "route.visited", "recorded-stop",
                { "from", "kind", "mapID", "subZone", "zone" }, { map = record.mapID }) end
        end
    elseif domain == "visits" then
        local name = Word(record.name)
        if name and subject.kind == "memoir" then return MemoirVisit(row, record, name, cutoff) end
        if name and subject.kind == "person" then
            local companion = ns.Characters.FullName(subject.id)
            if companion then
                local words = Fmt(L["I was in %2$s while %1$s was in my group."], companion, name)
                return words, nil, subject.id, nil, nil, { ns.UI.JourneyText.Narrative.Claim("group.roster-listed",
                    "recorded-instance-roster", row.at, words, {
                        { ref = row.ref, fields = { "id", "name", "instanceID", "startedAt" } },
                        { ref = row.ref, collection = "members", match = { guid = subject.id }, fields = { "guid" } },
                    }, { visit = record.id, companion = subject.id }) }
            end
        end
        if name and subject.kind == "creature" and type(subject.id) == "string" then
            local instance, encounter = subject.id:match("^encounter:(%d+):(%d+)$")
            if tonumber(instance) == record.instanceID then
                local faced
                for _, pull in ipairs(record.pulls or {}) do
                    if pull.id == tonumber(encounter) and Word(pull.name) then
                        faced = pull
                        if ns.Instances.PullOutcome(pull) == "success" then
                            local words = Fmt(L["The encounter with %s ended in victory."], pull.name)
                            local claim = ns.UI.JourneyText.EncounterClaim(record, pull, "success", words, "recorded-encounter-outcome")
                            if claim then claim.sources[1].ref = row.ref end
                            return words, nil, nil, nil, nil, claim and { claim }
                        end
                    end
                end
                if faced then
                    local words = Fmt(L["I faced %s."], faced.name)
                    local claim = type(faced.start) == "number" and ns.UI.JourneyText.Narrative.Claim(
                        "encounter.attempted", "recorded-encounter-start", faced.start, words, {
                            { ref = row.ref, collection = "pulls", match = { id = faced.id, start = faced.start },
                                fields = { "id", "start", "name" } },
                        }, { visit = record.id, encounter = faced.id })
                        or nil
                    return words, nil, nil, nil, nil, claim and { claim }
                end
            end
        end
        if name then return Claim(Fmt(L["I went to %s."], name), "instance.visited", "recorded-instance-entry",
            { "id", "name", "instanceID", "startedAt" }, { visit = record.id, instance = record.instanceID }) end
    elseif domain == "sessions" and subject.kind == "person" and record.source == "group" then
        local companion = ns.Characters.FullName(subject.id)
        if companion then return Fmt(L["I was in a group with %s."], companion), nil, subject.id end
    elseif domain == "matches" then
        local name = Word(record.mapName)
        if name then return Claim(Fmt(L["I went to %s."], name), "match.attended", "recorded-battleground-entry",
            { "id", "startedAt", "map", "mapID", "mapName" }, { match = record.id, map = record.map or record.mapID }) end
    elseif domain == "gearHistory" then
        local who = ns.Characters.FullName(row.counterpart)
        if who then
            local item = (subject.kind == "item" or subject.kind == "itemCopy") and SubjectName(subject, record)
            if item then return Fmt(L["I saw %1$s with %2$s."], who, item), nil, row.counterpart end
            return Fmt(L["I took note of %s’s equipment."], who), nil, row.counterpart
        end
    elseif domain == "reputationChanges" then
        local faction = Word(record.title)
        if faction and type(record.before) == "number" and type(record.after) == "number" then
            if record.after ~= record.before then
                local improved = record.after > record.before
                return Claim(Fmt(improved and L["My standing with %s improved."] or L["My standing with %s fell."], faction),
                    "reputation.changed", "recorded-standing-change", { "t", "factionID", "title", "before", "after" },
                    { faction = record.factionID, improved = improved })
            end
        end
    elseif domain == "interactions" then
        if kind == "given" and subject.kind == "memoir" then
            local source = ns.Journey.LISTS[row.linkedList]
            if source and source.historyTradeWords then
                local words, person, claims = source.historyTradeWords(row)
                return words, nil, person, nil, nil, claims
            end
            return
        end
        local name, guid = Mention(row)
        if kind == "trade" then
            local context = record.context or {}
            local item = SubjectName(subject, record)
            local given = name and item and ItemDirection(context.given, subject)
            local leg, direction = given, "given"
            if not leg then leg, direction = name and item and ItemDirection(context.received, subject), "received" end
            if leg then
                local itemHistories = ns.Rows.Get(kind).itemHistories
                local shared = direction == "received" and itemHistories and itemHistories(record, guid, leg)
                if shared then return shared[1].text, nil, guid, nil, nil, shared[1].claims end
                local words = Fmt(given and L["I gave %1$s to %2$s in a trade."] or L["I got %1$s from %2$s in a trade."], item, name)
                local ref = ns.History.TradeLineRef(record, direction, leg.slot)
                local claim = ref and ItemName(leg) == item and ns.UI.JourneyText.Narrative.Claim("item.transferred",
                    "recorded-trade-leg", row.at, words, {
                        { ref = ref, fields = { "$counterpart", "$transaction", "$kind", "slot", "itemID", "itemGUID",
                            "item", "link", "name", "itemName", "recipeName" } },
                    }, { counterpart = guid, direction = direction, item = leg.itemGUID, itemType = leg.itemID }) or nil
                return words, nil, guid, nil, nil, claim and { claim }
            end
            if name then return Claim(Fmt(L["I traded with %s."], name), "trade.completed", "recorded-trade-receipt",
                { "$counterpart", "type", "time", "context.tradeId" }, { counterpart = guid }, guid) end
        elseif kind == "whisper_in" and record.directContact == "in" and name then
            return Fmt(L["%s whispered to me."], name), nil, guid
        elseif kind == "whisper_out" and record.directContact == "out" and name then
            return Fmt(L["I whispered to %s."], name), nil, guid
        elseif name and guid then
            local spec = ns.Rows.PastEncounter(record)
            if spec and spec.text and spec.activity ~= "proximity" then
                return Word(Diary.PlainOutingText(spec.text(record, guid) or "")), nil, guid
            end
        end
    elseif domain == "chapterEvidence" and kind == "invite" and record.directContact == "in" then
        local name, guid = Mention(row)
        if name then return Claim(Fmt(L["%s invited me to join them."], name), "group.invited", "recorded-invitation",
            { "t", "kind", "guid", "directContact" }, { inviter = guid }, guid) end
    elseif domain == "deathHistory" then
        local place = FoundPlace(record)
        if place then return Claim(Fmt(L["I died in %s."], place), "character.died", "recorded-personal-death",
            { "id", "t", "mapID", "subZone", "zone" }, { map = record.mapID }) end
    elseif domain == "levels" and type(row.level or record.level) == "number" then
        local level = row.level or record.level
        return Claim(Fmt(L["I reached level %d."], level), "character.leveled", "recorded-level-milestone",
            { "at", "level", "$level" }, { level = level })
    elseif domain == "campfires" then
        local place = FoundPlace(record)
        if place then return Claim(Fmt(L["I rested by a campfire at %s."], place), "campfire.rested", "rest-at-recorded-place",
            { "t", "mapID", "subZone", "zone" }, { map = record.mapID, subzone = record.subZone }) end
    elseif domain == "combatEncounters" and kind == "kill" then
        local name = Word(record.name or record.foe)
        if name then return Fmt(L["I defeated %s."], name) end
    elseif domain == "ownRares" then
        local name = Word(record.name or subject.label)
        if name then return Fmt(L["I landed the killing blow on %s."], name) end
    elseif domain == "creatures" then
        local name = Word(record.name) or SubjectLabel(row, "creature")
        if name and kind == "kill" then
            return Fmt(record.personal and L["I defeated %s."] or L["%s was defeated."], name)
        end
        if name and kind == "attempt" then return Fmt(L["I faced %s."], name) end
    end
end

-- Offer the exact outgoing legs in their receipt order. The transaction's
-- ordinary summary remains available when no link can be read.
local function ReadingSources(owner, subject, row, accept)
    local read
    if subject.kind == "memoir" and row.linkedSlots then
        local outgoing = row.record.context.given
        for _, item in ipairs(type(outgoing) == "table" and outgoing or {}) do
            if type(item) == "table" and row.linkedSlots[item.slot] then
                local ref = ns.History.TradeLineRef(row.record, "given", item.slot)
                local leg = ref and ns.History.Resolve(owner, ref)
                if leg and not leg.hidden and leg.transaction == row.ref and leg.record == item then
                    if accept(leg) then read = true end
                end
            end
        end
    end
    if not read and not row.linkedOnly then return accept(row) end
    return read
end

local function Words(row, subject, cutoff, priorForm)
    local words, authored, person, form, label, claims = SubjectWords(row, subject, cutoff, priorForm)
    if not words or authored then return words, authored end
    local paragraph = type(words) == "table" and words or { { text = words, claims = claims } }
    local lines, descriptions = ns.UI.JourneyText.Narrative.Write({ paragraph })
    return lines[1], nil, person, form, label, descriptions[1]
end

local function RouteSource(row)
    local domain = row.domain
    return ns.Journey.LISTS[domain] ~= nil or domain == "route" or domain == "levels" or domain == "marks"
        or domain == "deathHistory"
end

local function Block(owner, row, subject, ref, cutoff, prior)
    ref = ref or row.ref
    if not ref then return end
    if subject.kind == "memoir" and not ns.Memoir.Admit(row) then return end
    local text, authored, person, form, label, descriptions = Words(row, subject, cutoff, prior and prior.subjectForm)
    if not text or authored then return end
    if form and form ~= "crafted-and-worn-dated" and prior
        and prior.subjectForm == form and prior.subjectLabel == label then text = prior.text end
    if form == "crafted" or form == "crafted-and-worn" then
        local record, unit = row.record, {}
        local add = ns.UI.JourneyText.Narrative.Claim
        descriptions = { add("item.crafted", "crafted-copy-origin", row.at, text, {
            { ref = ref, fields = { "kind", "t", "name", "link", "itemID", "itemGUID" } },
        }, { item = record.itemGUID, itemType = record.itemID }, unit) }
        if form == "crafted-and-worn" then
            descriptions[#descriptions + 1] = add("item.worn", "recorded-wear-of-crafted-copy", record.wear.t, text,
                { { ref = ref, fields = { "itemGUID", "wear.t" } } }, { item = record.itemGUID }, unit)
        end
    end
    local refs = { ref }
    for _, description in ipairs(descriptions or {}) do
        for _, source in ipairs(description.sources) do
            if source.ref and source.ref ~= ref then refs[#refs + 1] = source.ref end
        end
    end
    local support, people = ns.PublishedBook.Dependencies(owner, refs)
    if not support or next(support) == nil then return end
    people = people or {}
    if person then people[person] = true end
    local claims, complete = ns.PublishedBook.Claims(owner, text, descriptions, support, nil, nil, cutoff or ns.Now() + 1)
    local transfer = subject.kind == "memoir" and row.domain == "interactions" and row.kind == "given"
    return { key = ref, at = row.at, source = ref, text = text, support = support, people = people,
        route = (transfer or RouteSource(row)) or nil, stories = {}, subjectForm = form, subjectLabel = label,
        claims = claims, claimsComplete = complete }
end

local function Heading(owner, subject, row, ref)
    local live = Member(row, subject)
    if not live then return end
    local record = row.visible or row.record
    local name = SubjectName(live, record)
    if not name then return end
    local support, people = ns.PublishedBook.Dependencies(owner, { ref })
    if support and next(support) then
        -- A subject name selected from an index label may be inherited from
        -- another record. Certify titles tied to this exact name and entity.
        local fields
        if live.kind == "quest" and live.id == record.questID and name == Word(record.title) then
            fields = { "questID", "cycle", "title" }
        elseif (live.kind == "itemCopy" and live.id == record.itemGUID
            or live.kind == "item" and live.id == record.itemID) and name == ItemName(record) then
            fields = { "itemGUID", "itemID", "item", "link", "name", "itemName", "recipeName" }
        elseif live.kind == "instance" and live.id == record.instanceID and name == Word(record.name) then
            fields = { "instanceID", "name" }
        end
        local claims, complete
        if fields then
            claims, complete = ns.PublishedBook.Claims(owner, name, { ns.UI.JourneyText.Narrative.Claim(
                "heading.subject", "recorded-subject-name", row.at, name, { { ref = ref, fields = fields } },
                { kind = live.kind, id = live.id, cycle = live.cycle }) }, support)
        end
        return { title = name, titleSupport = support, titlePeople = people,
            titleRoute = RouteSource(row) or nil, fallbackTitle = LABELS[subject.kind],
            titleClaims = claims, titleClaimsComplete = complete }
    end
end

local function Repairs(owner, subject)
    return function(part, block, edition)
        local row = ns.History.Resolve(owner, block.source)
        local cutoff = subject.kind == "memoir" and edition.through or nil
        if subject.kind == "memoir" then
            return row and Block(owner, row, subject, block.source, cutoff, block)
        end
        local live = row and Member(row, subject)
        row = live and ns.History.SubjectRow(row, subject)
        return row and Block(owner, row, live, block.source, cutoff, block) or nil
    end, function(old)
        local ref = next(old.titleSupport or {})
        local row = ref and ns.History.Resolve(owner, ref)
        if row then return Heading(owner, subject, row, ref) end
    end
end

local function ReadingEdition(owner, subject, key)
    return ns.PublishedBook.SubjectReconcile(owner, key, Repairs(owner, subject))
end

-- Notes are read from their own stores. A generated edition is literal,
-- while author edits apply to all views, including Copy from a later page.
local function Authored(owner, subject, from, to, pause)
    local notes = {}
    local cursor
    repeat
        local result = Query(owner, subject, { authored = true, from = from, to = to, limit = PAGE, cursor = cursor })
        if not result then break end
        for _, row in ipairs(result.rows) do
            if NOTES[row.domain] and (not from or row.at >= from) then
                for _, field in ipairs(NOTE_FIELDS) do
                    local words = Word(row.record[field])
                    if words then
                        if row.domain == "encounterNotes" then
                            words = ns.UI.Format.DatedNote(words, row.record.writtenAt, row.at)
                        end
                        notes[#notes + 1] = { key = (row.ref or row.key) .. ":" .. field, source = row.ref,
                            at = row.at, words = words, authored = true, nextNote = field == "nextNote" }
                    end
                end
            end
        end
        cursor = result.cursor
        if cursor and pause then pause() end
    until not cursor
    table.sort(notes, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.key < b.key
    end)
    return notes
end

function Subject.Reading(owner, subject, cursor)
    local key = Subject.Key(subject)
    if not key then return end
    local query = Query(owner, subject, { limit = PAGE, cursor = cursor })
    if not query or query.status == "unavailable" or query.status == "stale" then return end
    local rows, name, writable = {}, SubjectName(subject), false
    local function Preview(row)
        local live = Member(row, subject) or subject
        name = name or SubjectName(live, row.visible or row.record)
        local text, authored = Words(row, live)
        if text and not authored and (row.ref or row.key) and (subject.kind ~= "memoir" or ns.Memoir.Admit(row)) then
            rows[#rows + 1] = { key = row.ref or row.key, source = row.ref, at = row.at,
                words = text, authored = authored }
            writable = writable or row.ref ~= nil and not authored
            return true
        end
    end
    for _, row in ipairs(query.rows) do ReadingSources(owner, subject, row, Preview) end
    local notes = Authored(owner, subject)
    local edition = ReadingEdition(owner, subject, key)
    if not name and not edition then return end
    if edition and owner == ns.ownGUID and not cursor then
        writable = false
        local newer = Query(owner, subject, { from = edition.through, limit = PAGE })
        if newer then
            writable = newer.cursor ~= nil
            local function CanWrite(row)
                local text, authored = Words(row, Member(row, subject) or subject)
                return row.at >= edition.through and row.ref and text and not authored
                    and (subject.kind ~= "memoir" or ns.Memoir.Admit(row))
            end
            for _, row in ipairs(newer.rows) do
                if ReadingSources(owner, subject, row, CanWrite) then writable = true; break end
            end
        end
        if not writable and subject.kind == "memoir" then
            writable = notes[#notes] and notes[#notes].at >= edition.through
        end
    end
    return {
        owner = owner, subject = subject, key = key, name = edition and edition.title or name,
        rows = rows, notes = notes, edition = edition, cursor = query.cursor,
        questBrief = subject.kind == "quest" and ns.Journey.QuestBrief(ns.Journey.For(owner), subject.id) or nil,
        writable = owner == ns.ownGUID and (writable or not edition and (query.cursor ~= nil
            or subject.kind == "memoir" and #notes > 0)) and not cursor,
    }
end

local function DistinctMemoirWear(owner, subject, candidates, cutoff)
    local recorded = {}
    for _, candidate in ipairs(candidates) do
        local row, block = candidate.row, candidate.block
        local copy = Word(row.record.itemGUID)
        if copy and row.owner == owner and row.domain == "upgrades" and block.claimsComplete
            and block.claims[1] and block.claims[1].predicate == "item.worn" then
            ns.ListFor(recorded, copy)[row.at] = true
        end
    end
    for _, candidate in ipairs(candidates) do
        local row, block = candidate.row, candidate.block
        if block.subjectForm == "crafted-and-worn" or block.subjectForm == "crafted-and-worn-dated" then
            local times = recorded[row.record.itemGUID]
            if times and times[row.record.wear.t] then
                -- Bind the craft to its own evidence. The identical wear has
                -- its own dated source and survives corrections to the craft.
                candidate.block = Block(owner, row, subject, nil, cutoff, { subjectForm = "crafted" }) or block
            end
        end
    end
end

local function Writer(owner, subject, base, cutoff, fixedHorizon, pause)
    local parts, title, day, used, heading = {}, SubjectName(subject)
    local candidates = subject.kind == "memoir" and {} or nil
    local linkedTitle = subject.kind ~= "person" and subject.kind ~= "activity" and subject.kind ~= "place"
    local function ReadSource(row)
        local live = Member(row, subject) or subject
        title = title or SubjectName(live, row.visible or row.record)
        local block = row.at > 0 and (not base or row.at >= base.through) and Block(owner, row, live, nil, cutoff)
        if block and candidates then
            candidates[#candidates + 1] = { row = row, block = block }
        elseif block then
            if not base and linkedTitle and not heading then heading = Heading(owner, subject, row, block.source) end
            local on = ns.DayStart(block.at)
            local part = parts[#parts]
            if on ~= day then
                part, day, used = { from = block.at, blocks = {} }, on, {}
                parts[#parts + 1] = part
            end
            -- Identical routine words are enough once in a dated paragraph.
            -- The suppressed occurrences retain their own original links.
            if not used[block.text] then
                part.to = block.at + 1
                part.blocks[#part.blocks + 1] = block
                used[block.text] = true
            end
        end
        return block ~= nil
    end
    local function Read(rows)
        for _, row in ipairs(rows) do ReadingSources(owner, subject, row, ReadSource) end
    end
    local function Stage()
        local notesOnly
        if candidates then
            DistinctMemoirWear(owner, subject, candidates, cutoff)
            local notes = Authored(owner, subject, base and base.through, cutoff, pause)
            parts = ns.Memoir.Chapters(owner, cutoff, candidates, notes)
            notesOnly = #parts == 0 and #notes > 0
        end
        if #parts == 0 and not notesOnly then return end
        local through = (candidates or fixedHorizon) and cutoff or parts[#parts].to
        if base then
            local nextEdition, combined = {}, {}
            for field, value in pairs(base) do nextEdition[field] = value end
            for _, part in ipairs(base.parts) do combined[#combined + 1] = part end
            for _, part in ipairs(parts) do combined[#combined + 1] = part end
            nextEdition.parts, nextEdition.through = combined, through
            nextEdition.authoredOnly = #combined == 0 and notesOnly or nil
            return nextEdition
        end
        if not title then return false end
        local people = subject.kind == "person" and { [subject.id] = true } or nil
        local edition = heading or { title = title, titlePeople = people,
            fallbackTitle = people and L["A person in my diary"] or nil }
        edition.through, edition.parts, edition.subjectPeople = through, parts, people
        edition.authoredOnly = notesOnly or nil
        return edition
    end
    return Read, Stage
end

function Subject.Write(owner, subject, active, done)
    local key = Subject.Key(subject)
    if not key or owner ~= ns.ownGUID then return false end
    local base = ns.PublishedBook.SubjectGet(owner, key)
    local from, cutoff = base and base.through, ns.Now() + 1
    if from and from >= cutoff then return false end
    local read, stage = Writer(owner, subject, base, cutoff)
    local selected, generation, language = ns.db, ns.wipeGeneration, ns.Locale.id
    local cursor
    local function Step()
        if active and not active() then return false end
        local query = Query(owner, subject, { from = from, to = cutoff, limit = PAGE, cursor = cursor })
        if selected ~= ns.db or generation ~= ns.wipeGeneration or language ~= ns.Locale.id
            or owner ~= ns.ownGUID or not query or query.status == "stale" or query.status == "unavailable" then
            if done then done(false) end
            return false
        end
        if query.cursor and not active then return false end
        read(query.rows)
        if query.cursor then
            cursor = query.cursor
            ns.After(0, Step)
            return true
        end
        local edition = ns.PublishedBook.SubjectGet(owner, key) == base and stage()
        local wrote = edition and ns.PublishedBook.SubjectWrite(owner, key, edition) or false
        if done then done(wrote) end
        return wrote
    end
    return Step()
end

local function RewriteSubjects(owner, cutoff)
    local subjects = { memoir = { kind = "memoir", id = owner } }
    for _, subject in ipairs(ns.History.Subjects(owner, { to = cutoff })) do
        local key = Subject.Key(subject)
        if key and not subjects[key] then subjects[key] = subject end
    end
    return subjects
end

local function Discoverable(subject)
    return subject.kind ~= "activity" and (subject.kind ~= "quest" or subject.cycle ~= nil)
        and (subject.kind ~= "place" or subject.subZone ~= nil)
end

local function DistinctReading(edition)
    local first
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if first and first ~= block.text then return true end
            first = block.text
        end
    end
    return false
end

local function AllSourcesRetained(owner, edition)
    if not edition then return true end
    local resolve = ns.History.Resolver(owner)
    for _, part in ipairs(edition.parts) do
        for _, block in ipairs(part.blocks) do
            if block.source and not resolve(block.source) then return false end
        end
    end
    return true
end

local function Recompose(owner, subject, horizon, pause)
    local read, stage = Writer(owner, subject, nil, horizon, true, pause)
    local cursor
    repeat
        local query = Query(owner, subject, { to = horizon, limit = PAGE, cursor = cursor })
        if not query or query.status == "stale" or query.status == "unavailable" then return end
        read(query.rows)
        cursor = query.cursor
        if cursor and pause then pause() end
    until not cursor
    return stage()
end

-- Keep the selected reading horizon while other play can append beyond it.
-- Eligibility and before/after wording are recomputed against this horizon
-- when a pending review needs revalidation.
function Subject.RewriteProposals(owner, cutoff, frozen, pause)
    local Book = ns.PublishedBook
    local subjects, keys = RewriteSubjects(owner, cutoff), {}
    for key in pairs(subjects) do keys[#keys + 1] = key end
    table.sort(keys)
    local proposals = {}
    for _, key in ipairs(keys) do
        local subject = subjects[key]
        local active = Book.SubjectGet(owner, key)
        local earlier = frozen and frozen[key]
        local base = active
        if earlier then base = earlier.base end
        local horizon = base and base.through or cutoff
        if horizon <= cutoff and (base or Discoverable(subject)) and AllSourcesRetained(owner, base) then
            local edition = Recompose(owner, subject, horizon, pause)
            if edition and (base or DistinctReading(edition)) then
                local notes = Authored(owner, subject, nil, horizon, pause)
                local reading = { edition = edition, subject = subject, notes = notes }
                local after = Subject.Copy(reading) or ""
                reading.edition = base
                local before = Subject.Copy(reading) or ""
                proposals[#proposals + 1] = { key = key, base = base, edition = edition, before = before, after = after,
                    category = subject.kind ~= "memoir" and LABELS[subject.kind] or nil,
                    evidence = Book.Signature({ edition, notes }, nil, true) }
            end
            if pause then pause() end
        end
    end
    return proposals
end

function Subject.RewriteUndo(owner, key, edition, newTail, subjects)
    local subject = subjects[key]
    if newTail then
        local heading
        if subject then
            for _, part in ipairs(edition.parts) do
                local block = part.blocks[1]
                local row = block and ns.History.Resolve(owner, block.source)
                heading = row and Heading(owner, subject, row, block.source)
                if heading then break end
            end
        end
        local revised = {}
        for field, value in pairs(edition) do revised[field] = value end
        for field, value in pairs(heading or {}) do revised[field] = value end
        revised.title = heading and heading.title or subject and LABELS[subject.kind] or L["Histories"]
        edition = revised
    end
    if not subject then return edition end
    local rebuild, reheading = Repairs(owner, subject)
    return ns.PublishedBook.RepairEdition(edition, ns.PublishedBook.SourceSignature(owner), nil, function(part, block)
        local replacement = rebuild(part, block, edition)
        if replacement then return { replacement } end
    end, nil, function() return reheading(edition) end)
end

Subject.RewriteSubjects = RewriteSubjects

local function IndexMemory(source, subject, name)
    if subject.kind ~= "person" and subject.kind ~= "place" then return end
    local row = ns.History.SubjectRow(source, subject)
    if not row or NOTES[row.domain] or row.domain == "gearHistory" then return end
    if row.domain == "route" and row.kind == "stop" and FoundPlace(row.record) == name then return end
    local words = Words(row, subject)
    return words and Word(Diary.PlainOutingText(words))
end

function Subject.Index(owner)
    local subjects, firstSources = ns.History.Subjects(owner, { firstSource = true })
    local rows = {}
    for _, subject in ipairs(subjects or {}) do
        local key, name = Subject.Key(subject), SubjectName(subject)
        if key and name then
            local precise = subject.cycle or subject.kind == "itemCopy" or subject.kind == "companion"
            local detail = precise and subject.firstAt and ns.UI.Format.ShortDate(subject.firstAt, true)
            if detail then detail = ns.Fmt(L["%1$s, %2$s"], detail, ns.UI.Format.Clock(subject.firstAt)) end
            rows[#rows + 1] = { key = key, words = name, section = LABELS[subject.kind],
                detail = detail, memory = IndexMemory(firstSources[subject], subject, name), subject = subject }
        end
    end
    table.sort(rows, function(a, b)
        if a.section ~= b.section then return a.section < b.section end
        if a.words ~= b.words then return a.words < b.words end
        return a.key < b.key
    end)
    return { name = L["Histories"], rows = rows }
end

function Subject.OpenSource(owner, ref, subject)
    local source = ns.History.Resolve(owner, ref)
    if not (source and Diary.page and Diary.page.ctx and Diary.page.ctx.me == owner) then return false end
    if subject.kind ~= "memoir" then source = ns.History.SubjectRow(source, subject) end
    if not source then return false end
    local destination = Diary.SourceDestination(owner, ref, source)
    return destination and Diary.OpenOutingDestination(destination) or false
end

function Subject.Lines(reading)
    local edition = reading.edition
    local lines, ni, writtenDay = {}, 1, nil
    local notes = reading.notes or {}
    local function NotesBefore(before)
        while notes[ni] and notes[ni].at < before do
            local note = notes[ni]
            lines[#lines + 1] = { key = note.key, source = note.source, words = note.words, at = note.at,
                section = Fmt(L["%1$s, %2$s"], ns.UI.Format.ShortDate(note.at, true),
                    note.nextNote and L["For next time"] or L["Your note"]) }
            ni = ni + 1
        end
    end
    for _, part in ipairs(edition and edition.parts or {}) do
        NotesBefore(part.from)
        if part.chapter and #part.blocks > 0 then
            local first = ns.UI.Format.ShortDate(part.from, true)
            local last = ns.UI.Format.ShortDate(part.to - 1, true)
            local dates = first ~= last and Fmt(L["From %1$s to %2$s##days"], first, last) or first
            lines[#lines + 1] = { key = "chapter:" .. part.from, words = dates }
            writtenDay = ns.DayStart(part.from)
        end
        for _, block in ipairs(part.blocks) do
            if not block.authored then
                NotesBefore(block.at)
                local day = ns.DayStart(block.at)
                local section
                if day ~= writtenDay then
                    section, writtenDay = ns.UI.Format.ShortDate(day, true), day
                end
                lines[#lines + 1] = { key = block.key, source = block.source, words = block.text, section = section, block = block }
            end
        end
    end
    NotesBefore(edition and reading.subject.kind == "memoir" and edition.through or math.huge)
    return lines
end

function Subject.Copy(reading)
    local edition = reading and reading.edition
    if not edition then return end
    local lines = { edition.title }
    for _, row in ipairs(Subject.Lines(reading)) do
        if row.section then lines[#lines + 1] = row.section end
        lines[#lines + 1] = row.words
    end
    if #lines > 1 then return table.concat(lines, "\n\n") end
end
