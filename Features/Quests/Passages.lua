-- Research passages are candidates for an actual, dated hand-in. The
-- catalog supplies words and their requirements; history supplies proof.
local _, ns = ...
local Passages = {}
ns.QuestPassages = Passages

local L = ns.L
local CURRENT_STATE = { quest_accepted = "accepted", objectives_met = "objectivesMet" }
local CURRENT_FIELD = { hand_in_npc = "handInNpcID", hand_in_map = "mapID", hand_in_instance = "handInInstanceID" }

local function Observed(owner, record)
    if not record.cycle or record.me and record.me ~= owner or record.custom or record.customOf or record.inserted then return end
    local ref = ns.History.Ref(record, "questEpisodes")
    return ref and not ns.History.IsErased(owner, ref)
end

local function Compatible(quest, record)
    return quest and (record.gameBuild == quest.build or record.gameBuild == nil and quest.unversioned)
end

local function Earlier(owner, anchor, quest, state, catalog, cache, recipient)
    cache.history = cache.history or ns.Journey.Range(ns.Journey.For(owner), "questEpisodes", 0, anchor.t)
    local sameCycle = state ~= "turnedIn"
    for _, prior in ipairs(cache.history) do
        if prior.questID == quest and prior.state == state and Observed(owner, prior)
            and (not recipient or prior.handInNpcID == recipient) then
            if sameCycle and prior.cycle == anchor.cycle or not sameCycle
                and (quest ~= anchor.questID or prior.cycle ~= anchor.cycle)
                and Compatible(catalog[quest], prior) then
                return prior
            end
        end
    end
end

local function Proof(condition, owner, anchor, catalog, cache)
    local fact = condition.fact
    local field = CURRENT_FIELD[fact]
    if field then
        local value = anchor[field]
        if type(value) ~= "number" or value <= 0 then return end
        local npc = anchor.handInNpcID
        if condition.recipient and type(npc) == "number" and npc > 0 then
            return value == condition.value and npc == condition.recipient, anchor, field, "handInNpcID"
        end
        return value == condition.value, anchor, field
    end
    local state = CURRENT_STATE[fact] or fact == "quest_turned_in" and "turnedIn"
    if not state then return end
    local quest = condition.quest or anchor.questID
    local key = state .. ":" .. quest
    if cache[key] == nil then cache[key] = Earlier(owner, anchor, quest, state, catalog, cache) or false end
    if cache[key] then return true, cache[key] end
end

local function AddSource(sources, record, field)
    for _, source in ipairs(sources) do
        if source.record == record then
            if field then
                for _, used in ipairs(source.fields) do if field == used then return end end
                source.fields[#source.fields + 1] = field
            end
            return
        end
    end
    local fields = { "questID", "cycle", "state", "t" }
    if record.state == "turnedIn" then fields[#fields + 1] = "gameBuild" end
    if field then fields[#fields + 1] = field end
    sources[#sources + 1] = { record = record, fields = fields }
end

local function Match(conditions, expected, owner, anchor, catalog, cache, sources)
    for _, condition in ipairs(conditions or {}) do
        local known, record, field, recipientField = Proof(condition, owner, anchor, catalog, cache)
        -- A missing observation cannot prove either side of a condition.
        if known ~= expected then return false end
        AddSource(sources, record, field)
        if recipientField then AddSource(sources, record, recipientField) end
    end
    return true
end

function Passages.CombatObjective(questID, build)
    local combat = ns.QuestPassageCombat and ns.QuestPassageCombat[questID]
    if combat and combat.build == build then return combat.objective end
end

function Passages.CombatChange(detail, objective)
    local changes = detail and detail.changes
    local change = type(changes) == "table" and #changes == 1 and changes[1]
    if type(change) == "table" and change.kind == "monster" and change.index == objective.index and change.need == objective.count
        and type(change.from) == "number" and type(change.to) == "number"
        and change.from >= 0 and change.to > change.from and change.to <= change.need then return change end
end

local function CombatActivity(owner, anchor, from, objective, sources)
    local journey = ns.Journey.For(owner)
    local own, party, complete = 0, 0, 0
    local evidence = {}
    for _, detail in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", from, anchor.t)) do
        if detail.questID == anchor.questID and detail.cycle == anchor.cycle and type(detail.combat) == "table"
            and type(detail.from) == "number" and detail.from >= from and detail.from <= detail.t
            and ns.JourneyID(detail.encounter) and Observed(owner, detail) then
            local proof, change = detail.combat, Passages.CombatChange(detail, objective)
            if change and proof.npc == objective.npc and proof.build == anchor.gameBuild
                and type(proof.own) == "number" and proof.own >= 0 and proof.own % 1 == 0
                and type(proof.party) == "number" and proof.party >= 0 and proof.party % 1 == 0
                and proof.own + proof.party == change.to - change.from and change.from >= complete then
                own, party, complete = own + proof.own, party + proof.party, change.to
                evidence[#evidence + 1] = { record = detail, collection = "changes", match = { index = change.index },
                    fields = { "$record.questID", "$record.cycle", "$record.t", "$record.from", "$record.encounter",
                        "$record.combat.npc", "$record.combat.build", "$record.combat.own", "$record.combat.party",
                        "kind", "from", "to", "need" } }
            end
        end
    end
    if own + party == 0 then return end
    for _, source in ipairs(evidence) do sources[#sources + 1] = source end
    return { own = own, party = party, words = objective.words }
end

local function Tally(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

function Passages.RecordedCombat(owner, anchor)
    if not (anchor.state == "turnedIn" and anchor.gameBuild and Observed(owner, anchor)) then return end
    local from = anchor.acceptedAt or 0
    local targets, progress, ordered = {}, {}, {}
    local journey = ns.Journey.For(owner)
    for _, detail in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", from, anchor.t)) do
        if detail.questID == anchor.questID and detail.cycle == anchor.cycle
            and type(detail.from) == "number" and detail.from >= from and detail.from <= detail.t
            and ns.JourneyID(detail.encounter) and Observed(owner, detail) then
            for _, change in ipairs(detail.changes or {}) do
                local proof = change.combat
                if type(proof) == "table" and proof.build == anchor.gameBuild
                    and type(proof.name) == "string" and proof.name ~= "" and Tally(proof.npc) and proof.npc > 0
                    and change.kind == "monster" and Tally(change.index) and Tally(change.need)
                    and Tally(change.from) and Tally(change.to) and change.to > change.from and change.to <= change.need
                    and change.from >= (progress[change.index] or 0)
                    and Tally(proof.own) and Tally(proof.party) and proof.own + proof.party == change.to - change.from then
                    local target = targets[proof.npc]
                    if not target then
                        target = { name = proof.name, own = 0, party = 0, sources = {} }
                        targets[proof.npc], ordered[#ordered + 1] = target, target
                    end
                    if target.name == proof.name then
                        target.own, target.party = target.own + proof.own, target.party + proof.party
                        target.sources[#target.sources + 1] = {
                            record = detail, collection = "changes", match = { index = change.index },
                            fields = { "$record.questID", "$record.cycle", "$record.t", "$record.from", "$record.encounter",
                                "kind", "from", "to", "need", "combat.npc", "combat.name", "combat.build",
                                "combat.own", "combat.party" },
                        }
                        progress[change.index] = change.to
                    end
                end
            end
        end
    end
    return ordered
end

function Passages.Research(kind, id)
    if not ns.QuestResearchData and ns.LoadQuestResearch then
        ns.QuestResearchData = ns.LoadQuestResearch()
    end
    local subjects = ns.QuestResearchData and ns.QuestResearchData[kind]
    return subjects and subjects[id]
end

-- The capture path only needs the combat index. Build the prose catalogue
-- the first time a reading evaluates a hand-in.
function Passages.Catalog()
    if not ns.QuestPassageData and ns.LoadQuestPassageData then
        ns.QuestPassageData = ns.LoadQuestPassageData()
        ns.LoadQuestPassageData = nil
    end
    return ns.QuestPassageData
end

function Passages.Select(owner, anchor, from, afterItem)
    if anchor.state ~= "turnedIn" then return end
    local data = Passages.Catalog()
    if not data then return end
    local options, quest = data.passages[anchor.questID], data.quests[anchor.questID]
    if not options or not Compatible(quest, anchor) or not Observed(owner, anchor) then return end

    local cache = {}
    for _, passage in ipairs(options) do
        local sources = {}
        AddSource(sources, anchor, "title")
        -- An arc may be anchored at this turn-in without telling its ending.
        local role = passage.role or data.defaultRole
        if (role == "questCompletion" or role == "arc" and not afterItem)
            and Match(passage.required, true, owner, anchor, data.quests, cache, sources)
            and Match(passage.excluded, false, owner, anchor, data.quests, cache, sources)
            and Match(passage.knowledge, true, owner, anchor, data.quests, cache, sources) then
            local combat = from and quest.combat and passage.combatEnding
                and CombatActivity(owner, anchor, anchor.acceptedAt or 0, quest.combat, sources)
            return passage, sources, quest.title, combat
        end
    end
end

-- Optional adapters for reviewed completions. A quest/build/variant and its
-- existing eligibility conditions select verified world facts, not a deed by
-- themselves. Delivery can refer back to a visible same-attempt item beat only
-- when the final item change matches the canonical objective index. A featured
-- reward needs an exact receipt on the anchor, and a personal callback needs
-- its own retained, earlier hand-in with the verified recipient.
-- The human-reviewed manuscripts remain in the catalog for archival use.
local completions = {
    [6] = {
        variant = "reviewed-hand-in",
        delivery = { objective = 1, item = L["Garrick Padfoot’s head"] },
        canon = L["The bandit had made trouble for the abbey’s farmers and merchants."],
    },
    [1706] = {
        variant = "reviewed-hand-in",
        rewardItem = 6971, -- Fire Hardened Coif, Forever item ID
        prior = { quest = 1705, recipient = 1416,
            words = L["I’d brought him burning blood and burning rock for Furen’s new forging method."] },
    },
}

-- Call with the passage and sources returned by Select for this anchor. The
-- caller renders the returned context alongside independently bound deeds.
function Passages.Completion(owner, anchor, passage, sources)
    local data = passage and completions[anchor.questID]
    if not (data and data.variant == passage.variant) then return end
    local context, evidence = data.canon, sources
    if data.prior and ns.Quests.ObservedQuestStep(owner, anchor) then
        local prior = data.prior
        local step = Earlier(owner, anchor, prior.quest, "turnedIn", Passages.Catalog().quests, {}, prior.recipient)
        if step then
            context, evidence = prior.words, {}
            for i, source in ipairs(sources) do evidence[i] = source end
            AddSource(evidence, step, "handInNpcID")
        end
    end
    return data, context, evidence
end

-- Reviewed Forever quest content for dated hand-ins with no native attempt,
-- recipient or build fields. Quest identity supplies the canonical errand;
-- the reader still requires dated observations of the stated steps.
local archived = {
    [92742] = {
        text = L["I brought Alba Fairmoon water samples from the wells at the Jansen Stead and the Molsen Farm."],
    },
    [92745] = {
        earlier = 92742,
        text = L["The well samples had turned up toxic metals. I reported back on the Defias mines Alba Fairmoon had sent me to investigate."],
    },
    [92747] = {
        earlier = 92745,
        text = L["The search for what had poisoned Westfall’s wells took me on to Moonbrook. I reported back on signs of mining there."],
    },
}

function Passages.Archived(questID)
    return archived[questID]
end

-- Required objective transitions, checked against the observed objective label.
-- https://db.icy-veins.com/wow-forever/quests/92753
-- https://db.icy-veins.com/wow-forever/quests/92819
-- The first task places the explosives. The second uses the detonator.
Passages.ObjectiveDeeds = {
    [92753] = { build = 71139, objective = "Explosives placed", kind = "placedBeside",
        object = L["the explosives"], landmark = L["the forge in the Deadmines"] },
    [92819] = { build = 71139, objective = "Detonator used", kind = "triggered",
        instrument = L["the detonator"], predecessor = 92753 },
}

local function ObjectiveDeed(owner, journey, milestone)
    local deed = Passages.ObjectiveDeeds[milestone.questID]
    if not deed or milestone.gameBuild ~= deed.build or milestone.state ~= "objectivesMet"
        or not Observed(owner, milestone) then return end
    local observation = ns.Quests.ObjectiveObservation(journey, milestone)
    if not observation or not Observed(owner, observation) then return end
    local changes = observation.changes
    local goal = changes and #changes == 1 and changes[1]
    if goal and goal.key == deed.objective and goal.need == 1 and goal.from == 0 and goal.to == 1
        and goal.wasDone == false and goal.done == true then
        return deed, observation
    end
end

-- The archive can date a hand-in missed by native capture. Pair it with an
-- unambiguous disappearance at the same second before using that attempt's
-- earlier objective evidence. Keep both records in their original domains.
function Passages.MatchArchivedObjective(owner, journey, questID, at)
    if not journey or not Passages.ObjectiveDeeds[questID] then return end
    local removal
    for _, record in ipairs(ns.Journey.Range(journey, "questEpisodes", at, at + 1)) do
        if record.questID == questID then
            if removal or record.state ~= "unknown" or not ns.Quests.ObservedQuestStep(owner, record) then return end
            removal = record
        end
    end
    if not removal or not removal.acceptedAt then return end
    local milestone
    for _, record in ipairs(ns.Journey.Range(journey, "questEpisodes", removal.acceptedAt, removal.t)) do
        if record.questID == questID and record.cycle == removal.cycle and record.state == "objectivesMet" then
            if milestone then return end
            milestone = record
        end
    end
    if not milestone then return end
    local deed, observation = ObjectiveDeed(owner, journey, milestone)
    if not deed then return end
    for _, later in ipairs(ns.Journey.Range(journey, "questObjectiveObservations", milestone.t + 1, removal.t + 1)) do
        if later.questID == questID and later.cycle == removal.cycle and later.outcome == "reopened" then return end
    end
    return deed, { removal = removal, milestone = milestone, observation = observation }
end

-- The objective log establishes the deed's result, without attributing the
-- interaction to a particular member of the party.
function Passages.ObjectiveDeedWords(deed, prior)
    if deed.kind == "placedBeside" then
        return ns.Fmt(L["With %1$s in place beside %2$s, I handed in the task."], deed.object, deed.landmark)
    elseif deed.kind == "triggered" then
        if prior and prior.kind == "placedBeside" then
            return ns.Fmt(L["I handed in the task after %1$s by %2$s had been set off."], prior.object, prior.landmark)
        end
        return ns.Fmt(L["I handed in the task after %s had been used."], deed.instrument)
    end
end
