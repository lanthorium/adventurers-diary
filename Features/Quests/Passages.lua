-- Research passages are candidates for an actual, dated hand-in. The
-- catalog supplies words and their requirements; history supplies proof.
local _, ns = ...
local Passages = {}
ns.QuestPassages = Passages

local CURRENT_STATE = { quest_accepted = "accepted", objectives_met = "objectivesMet" }
local CURRENT_FIELD = { hand_in_npc = "handInNpcID", hand_in_map = "mapID" }

local function Observed(owner, record)
    if not record.cycle or record.me and record.me ~= owner or record.custom or record.customOf or record.inserted then return end
    local ref = ns.History.Ref(record, "questEpisodes")
    return ref and not ns.History.IsErased(owner, ref)
end

local function Compatible(quest, record)
    return quest and (record.gameBuild == quest.build or record.gameBuild == nil and quest.unversioned)
end

local function Earlier(owner, anchor, quest, state, catalog, cache)
    cache.history = cache.history or ns.Journey.Range(ns.Journey.For(owner), "questEpisodes", 0, anchor.t)
    local sameCycle = state ~= "turnedIn"
    for _, prior in ipairs(cache.history) do
        if prior.questID == quest and prior.state == state and Observed(owner, prior) then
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
        if type(value) == "number" and value > 0 then return value == condition.value, anchor, field end
        return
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
        local known, record, field = Proof(condition, owner, anchor, catalog, cache)
        -- A missing observation cannot prove either side of a condition.
        if known ~= expected then return false end
        AddSource(sources, record, field)
    end
    return true
end

function Passages.Research(kind, id)
    if not ns.QuestResearchData and ns.LoadQuestResearch then
        ns.QuestResearchData = ns.LoadQuestResearch()
    end
    local subjects = ns.QuestResearchData and ns.QuestResearchData[kind]
    return subjects and subjects[id]
end

function Passages.Select(owner, anchor)
    local data = ns.QuestPassageData
    if not data or anchor.state ~= "turnedIn" then return end
    local options, quest = data.passages[anchor.questID], data.quests[anchor.questID]
    if not options or not Compatible(quest, anchor) or not Observed(owner, anchor) then return end

    local cache = {}
    for _, passage in ipairs(options) do
        local sources = {}
        AddSource(sources, anchor, "title")
        if Match(passage.required, true, owner, anchor, data.quests, cache, sources)
            and Match(passage.excluded, false, owner, anchor, data.quests, cache, sources)
            and Match(passage.knowledge, true, owner, anchor, data.quests, cache, sources) then
            return passage, sources, quest.title
        end
    end
end
