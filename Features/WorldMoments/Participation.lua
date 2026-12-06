-- Public-event announcements describe what the character heard. A personal
-- hand-in or a verified tournament catch adds what they did themselves.
local _, ns = ...
local Journey, Text, L, Fmt = ns.Journey, ns.UI.JourneyText, ns.L, ns.Fmt
local WorldMoments = ns.WorldMoments
local QUESTS = "questEpisodes"
local MASTER_ANGLER = 8193
local STRANGLETHORN = 1434
local TOURNAMENT_FISH = { [19803] = true, [19805] = true, [19806] = true, [19807] = true }
local START, POOLS_CLOSE, HAND_INS_CLOSE = 14 * 60, 16 * 60, 17 * 60
local SAME_TOURNAMENT = 4 * 3600
local active

local function SundayMinute()
    local calendar = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
    local day = calendar and ns.Plain(calendar())
    if type(day) ~= "table" or ns.Plain(day.weekday) ~= 1 then return end
    local hour, minute = ns.Plain(day.hour), ns.Plain(day.minute)
    if type(hour) == "number" and type(minute) == "number" then return hour * 60 + minute end
end

local function FishingMoment(journey, at, state)
    for _, record in ipairs(WorldMoments.Recent(journey, at - SAME_TOURNAMENT, at + 1)) do
        if record.kind == "fishingExtravaganza" and record.state == state
            and not (record.custom or record.inserted or record.customOf) then return record end
    end
end

function WorldMoments.FishingChapter(record, journey)
    if record.custom or record.customOf or record.inserted then return end
    local caught = record.kind == "fishingExtravaganza" and record.state == "fished"
    local won = record.questID == MASTER_ANGLER and record.state == "turnedIn"
    if not (caught or won) then return end
    local first = won and FishingMoment(journey, record.t, "fished") or record
    local day = ns.DayStart((first or record).t)
    return { kind = "world-event", key = "fishing-extravaganza:" .. day, id = record.diaryRecordID or record.t,
        name = L["Stranglethorn Fishing Extravaganza"], decisive = true }
end

-- The optional fishing journal retains the character's first genuine catch
-- of a species. The diary's own route has to corroborate its zone and time.
-- Older records can establish participation without a historical result.
function WorldMoments.RecoverFishingCatch(journey, journal)
    local catches = {}
    for id in pairs(TOURNAMENT_FISH) do
        local entry = ns.Plain(journal[id])
        local catch = type(entry) == "table" and ns.Plain(entry.firstCatch)
        local at = type(catch) == "table" and ns.Plain(catch.at)
        local map = type(catch) == "table" and ns.Plain(catch.map)
        if type(at) == "number" and at > 0 and at <= ns.Now() and map == STRANGLETHORN then
            local seg, routeMap = Journey.At(journey, at)
            if seg and (seg.kind == "road" or seg.kind == "stop") and at >= seg.from and at <= seg.to
                and ns.ZoneOf(routeMap) == STRANGLETHORN then
                catches[#catches + 1] = { t = at, itemID = id }
            end
        end
    end
    table.sort(catches, function(a, b) return a.t < b.t or (a.t == b.t and a.itemID < b.itemID) end)
    for _, catch in ipairs(catches) do
        local known
        for _, record in ipairs(WorldMoments.Recent(journey, catch.t - SAME_TOURNAMENT, catch.t + SAME_TOURNAMENT)) do
            if record.kind == "fishingExtravaganza" and record.state == "fished"
                and not (record.customOf or record.inserted) then known = true; break end
        end
        if not known then
            -- The original route already supplies the sitting.
            catch.kind, catch.state, catch.source = "fishingExtravaganza", "fished", "catchJournal"
            Journey.Append(journey, "worldMoments", catch, { mapID = STRANGLETHORN })
        end
    end
end

local function Close(state)
    if active ~= state or Journey.Kept() ~= state.journey then return end
    local minute = SundayMinute()
    local now = ns.Now()
    if not minute or now - state.record.t >= SAME_TOURNAMENT then active = nil; return end
    if minute <= HAND_INS_CLOSE then
        ns.After((HAND_INS_CLOSE + 1 - minute) * 60, function() Close(state) end)
        return
    end
    active = nil
    -- Require the live weekly completion query as well as a verified catch
    -- and the realm clock. A missing or restricted answer leaves it open.
    local completed = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if not completed or ns.Plain(completed(MASTER_ANGLER)) ~= false then return end
    if FishingMoment(state.journey, now, "fished") ~= state.record then return end
    for _, quest in ipairs(Journey.Range(state.journey, QUESTS, state.opens, now + 1)) do
        if quest.questID == MASTER_ANGLER and quest.state == "turnedIn"
            and not (quest.custom or quest.inserted or quest.customOf) then return end
    end
    ns.WorldMoments.Add(state.journey, { kind = "fishingExtravaganza", state = "closed", t = now,
        caughtAt = state.record.t, itemID = state.record.itemID }, {})
end

ns.On("SD_OWN_FISH_CAUGHT", function(_, journey, itemID, at, where)
    if not TOURNAMENT_FISH[itemID] then return end
    local record = FishingMoment(journey, at, "fished")
    if not record then
        record = ns.WorldMoments.Add(journey, { kind = "fishingExtravaganza", state = "fished", itemID = itemID, t = at }, where)
    end
    if not record or (active and active.record == record) then return end
    local minute = SundayMinute()
    if minute and minute >= START and minute < POOLS_CLOSE then
        local state = { journey = journey, record = record, opens = at - (minute - START + 1) * 60 }
        active = state
        -- Allow the Booty Bay hand-in window as well as the fishing window.
        ns.After((HAND_INS_CLOSE + 1 - minute) * 60, function() Close(state) end)
    end
end)

ns.On("PLAYER_LOGOUT", function() active = nil end)
ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "keepRoute" and not value then active = nil end
end)

-- QuestSort ID from the Forever quest data. A generic seasonal sort does
-- not identify an event, even when an announcement was recently heard.
local WORDS = { [-364] = L["I turned in “%s” for the Darkmoon Faire."] }

ns.On("SD_OWN_QUEST_HAND_IN_RECORDED", function(_, journey, record)
    if ns.dbReadOnly or Journey.Kept() ~= journey or record.state ~= "turnedIn" then return end
    if record.questID == MASTER_ANGLER then
        if active and active.journey == journey then active = nil end
        local close = FishingMoment(journey, record.t, "closed")
        if close then
            close.state = "superseded"
            Journey.Revise(journey, "worldMoments", close)
        end
        return
    end
    local sort = ns.QuestieBridge.QuestSort(record.questID)
    if not sort or not WORDS[sort] then return end
    record.eventQuestSort = sort
    Journey.Revise(journey, QUESTS, record)
end)

Text.RegisterLines("world-participation", { at = 83.5, lines = function() end,
    episodes = Text.RecordEpisodes(QUESTS, 50, function(record)
        if record.state ~= "turnedIn" or record.custom or record.customOf or record.inserted then return end
        local id = ("quest:%s:%s"):format(record.questID, record.cycle)
        if record.questID == MASTER_ANGLER then
            local line = L["I brought Riggle Bassbait forty Speckled Tastyfish and earned a winning place in the Stranglethorn Fishing Extravaganza."]
            local claim = Text.Narrative.Claim("quest.event-hand-in", "recorded-winning-hand-in", record.t, line,
                { { record = record, fields = { "t", "questID", "cycle", "state" } } })
            return { id = id, text = line, title = L["A winning place in the fishing contest"], claims = { claim }, priority = 62 }
        end
        local words = WORDS[record.eventQuestSort]
        if not words then return end
        local title = Text.Written(record.title)
        if title == "" then return end
        local line = Fmt(words, title)
        local claim = Text.Narrative.Claim("quest.event-hand-in", "recorded-event-quest-sort", record.t, line,
            { { record = record, fields = { "t", "questID", "cycle", "title", "state", "eventQuestSort" } } },
            { quest = record.questID, cycle = record.cycle, questSort = record.eventQuestSort })
        -- Use the ordinary quest's story ID and source. The event version
        -- can lead on a quiet hand-in; richer quest beats retain priority.
        return { id = id, text = line, title = title, claims = { claim } }
    end),
})
