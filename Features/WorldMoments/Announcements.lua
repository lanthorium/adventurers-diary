-- NPC chat can travel farther than its sender is visible. System chat has
-- no broadcast-radius field. Record the strongest scope the signal supports.
local _, ns = ...
local WorldMoments = ns.WorldMoments
local Journey = ns.Journey
local MERGE_SECONDS = 60
local SCOPE = { news = 1, realm = 2, nearby = 3 }

-- These are incoming English chat forms, independent of the language used
-- to write the diary. Match whole public-event declarations, not chatter
-- that happens to mention a festival. No event or NPC names are required.
local FORMS = {
    { "began", "^let the ()(.+)() begin$" },
    { "began", "^()(.+)() has begun$" },
    { "began", "^()(.+)() have begun$" },
    { "began", "^()(.+)() begins$" },
    { "began", "^()(.+)() begin$" },
    { "began", "^()(.+)() is now open$" },
    { "ended", "^()(.+)() has ended$" },
    { "ended", "^()(.+)() have ended$" },
    { "ended", "^()(.+)() ends$" },
    { "ended", "^()(.+)() end$" },
    { "ended", "^()(.+)() is over$" },
    { "ended", "^()(.+)() are over$" },
    { "ended", "^()(.+)() is now closed$" },
}
local PUBLIC_EVENTS = {
    ceremony = true, festival = true, festivities = true, celebration = true,
    fair = true, faire = true, feast = true, fireworks = true, parade = true,
    procession = true, tournament = true, extravaganza = true,
}
local CLAUSE_WORDS = { i = true, my = true, you = true, your = true, ["if"] = true, before = true,
    after = true, ["until"] = true, when = true, ["while"] = true, that = true }

local function PublicTitle(title)
    if #title > 96 or title:find("[%[%]<>:/?!@]") then return false end
    local event
    for word in title:gmatch("%a+") do
        if CLAUSE_WORDS[word] then return false end
        if PUBLIC_EVENTS[word] then event = true end
    end
    return event
end

local function Read(text, system, npcID, event)
    local locale = GetLocale()
    if locale ~= "enUS" and locale ~= "enGB" then return end
    if type(text) ~= "string" or #text > 240 or text:find("[%c|]") then return end
    local line = text:gsub("…", " "):gsub("%.%.%.+", " "):gsub(" +", " ")
        :gsub("^ +", ""):gsub("[%s%.!]+$", "")
    local lower = line:lower()
    -- These are the game's heralds. A creature mentioning the arena or the
    -- warchief in unrelated dialogue does not identify a public occasion.
    if event == "CHAT_MSG_MONSTER_YELL" then
        if npcID == 14508 and lower:find("extra treasure", 1, true) and lower:find("gurubashi arena", 1, true) then
            return ns.L["the Gurubashi Arena chest contest"], "reported"
        end
        if npcID == 269863 and (lower:find("rend blackhand has been slain", 1, true)
            or lower:find("have slain rend blackhand", 1, true)
            or lower:find("have slain warchief rend blackhand", 1, true)
            or lower:find("have killed warchief rend blackhand", 1, true)) then
            return ns.L["the fall of Rend Blackhand"], "reported"
        end
    end
    if npcID == 12580 and (event == "CHAT_MSG_MONSTER_SAY" or event == "CHAT_MSG_MONSTER_YELL")
        and (lower == "follow me, friends. to stormwind keep" or lower == "the masquerade is over, lady prestor") then
        return ns.L["the Great Masquerade"], "reported"
    end
    local start, realm
    if system then
        start = lower:match("^realm%-wide announcement:%s*()") or lower:match("^realm announcement:%s*()")
        realm = start ~= nil
        start = start or lower:match("^server announcement:%s*()") or lower:match("^announcement:%s*()")
    else
        start = lower:match("^hear ye[!,]%s*hear ye[!,]%s*()")
            or lower:match("^hear ye[!,]%s*()") or lower:match("^%%s announces:%s*()")
    end
    if start then
        line, lower = line:sub(start), lower:sub(start)
    end
    for _, form in ipairs(FORMS) do
        local from, _, to = lower:match(form[2])
        if from then
            if lower:sub(from, from + 3) == "the " then from = from + 4 end
            if PublicTitle(lower:sub(from, to - 1)) then
                return line:sub(from, to - 1), form[1], realm
            end
        end
    end
end

local DIRECT = { "target", "focus", "mouseover" }
local function Nearby(guid)
    if not guid then return end
    local function Match(unit)
        if WorldMoments.Visible(unit) and ns.Plain(UnitGUID(unit)) == guid then return unit end
    end
    return ns.Units.Each(DIRECT, Match) or ns.Units.Each(ns.Units.Plates, Match)
end

local function Receive(event, text, sender, ...)
    local system = event == "CHAT_MSG_SYSTEM"
    local journey = WorldMoments.Live(system)
    if not journey then return end
    local guid = select(10, ...) -- chat argument 12, after text and sender
    if ns.IsSecret(guid) or ns.IsSecret(sender) then return end
    if guid == "" or guid == "0000000000000000" then guid = nil end
    local npcID
    if system then
        if guid or (sender and sender ~= "") then return end
    elseif guid then
        if type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" then return end
        npcID = ns.NpcID(guid)
        if not npcID then return end
    end
    local title, state, realm = Read(ns.Plain(text), system, npcID, event)
    if not title then return end

    local unit = not system and Nearby(guid)
    local source = unit and "nearby" or (realm and "realm" or "news")
    local where = unit and WorldMoments.Where() or {}
    local name = unit and ns.Plain((UnitName(unit)))
    if type(name) ~= "string" or name == "" or name == (UNKNOWNOBJECT or "Unknown") or name == UNKNOWN then name = nil end
    local now = ns.Now()
    local key, speakerNpcID = title:lower(), unit and npcID or nil
    local generic = PUBLIC_EVENTS[key] == true
    for _, prior in ipairs(WorldMoments.Recent(journey, now - MERGE_SECONDS, now + 1)) do
        local bothNearby = source == "nearby" and prior.source == "nearby"
        if prior.kind == "announcement" and prior.state == state and prior.title:lower() == key
            and now - (prior.heardAt or prior.t) <= MERGE_SECONDS
            and (not generic or prior.source == source)
            and (not bothNearby or (prior.mapID == where.mapID and (not generic or prior.speakerNpcID == speakerNpcID))) then
            if SCOPE[source] > SCOPE[prior.source]
                or (unit and not (prior.x and prior.y) and where.x and where.y) then
                prior.source, prior.title = source, title
                if unit then
                    prior.name, prior.speakerNpcID = name, speakerNpcID
                    prior.mapID, prior.x, prior.y = where.mapID, where.x, where.y
                    prior.zone, prior.subZone = where.zone, where.subZone
                    prior.heardAt = prior.heardAt or prior.t
                    Journey.Retime(journey, "worldMoments", prior, now)
                    ns.Sittings.Note(journey, now)
                end
                Journey.Revise(journey, "worldMoments", prior)
            end
            return
        end
    end
    WorldMoments.Add(journey, { kind = "announcement", title = title, state = state, source = source,
        name = name, speakerNpcID = speakerNpcID, t = now }, where)
end

for _, event in ipairs({ "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL", "CHAT_MSG_MONSTER_EMOTE", "CHAT_MSG_SYSTEM" }) do
    ns.On(event, Receive)
end
