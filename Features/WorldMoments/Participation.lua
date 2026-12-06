-- Public-event announcements describe what the character heard. A personal
-- hand-in or a verified tournament catch adds what they did themselves.
local _, ns = ...
local Journey, Text, L, Fmt = ns.Journey, ns.UI.JourneyText, ns.L, ns.Fmt
local WorldMoments = ns.WorldMoments
local QUESTS = "questEpisodes"
local MASTER_ANGLER = 8193
local STRANGLETHORN = 1434
local TASTYFISH = 19807
local WINNING_CATCH = 40
local TOURNAMENT_FISH = { [19803] = true, [19805] = true, [19806] = true, [TASTYFISH] = true }
local OUTCOMES = { closed = true, won = true, unconfirmed = true, likelyLost = true }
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

local function FishingMoment(journey, at, state, from, newest)
    local last
    for _, record in ipairs(WorldMoments.Recent(journey, from or at - SAME_TOURNAMENT, at + 1)) do
        if record.kind == "fishingExtravaganza" and (record.state == state or state == "result" and OUTCOMES[record.state])
            and not (record.custom or record.inserted or record.customOf) then
            if not newest then return record end
            last = record
        end
    end
    return last
end

local function ContestWindow(now)
    local minute = SundayMinute()
    if not minute or minute < START then return end
    local opening = now - (minute - START) * 60
    -- Calendar time has only minute precision. A verified tournament fish
    -- supplies participation even at either edge of that minute.
    return minute, opening - 59, opening + (POOLS_CLOSE - START) * 60
end

function WorldMoments.FishingChapter(record, journey)
    if record.custom or record.customOf or record.inserted then return end
    local caught = record.kind == "fishingExtravaganza" and record.state == "fished"
    local cashed = record.kind == "fishingExtravaganza" and record.state == "cashed"
    local outcome = record.kind == "fishingExtravaganza" and OUTCOMES[record.state]
    local won = record.questID == MASTER_ANGLER and record.state == "turnedIn"
    if not (caught or cashed or outcome or won) then return end
    local first = won and FishingMoment(journey, record.t, "fished") or record
    local day = ns.DayStart(record.caughtAt or record.cashOutAt or (first or record).t)
    if (outcome or cashed) and ns.DayStart(record.t) ~= day then return end
    return { kind = "world-event", key = "fishing-extravaganza:" .. day, id = record.diaryRecordID or record.t,
        name = L["Stranglethorn Fishing Extravaganza"], decisive = true }
end

local function JournalTotal(journal)
    local entry = ns.Plain(journal[TASTYFISH])
    local total = type(entry) == "table" and ns.Plain(entry.c)
    if type(total) == "number" and total > 0 and total % 1 == 0 then return total end
end

local function KeepJournalTotal(journey, record, total, before)
    before = before == 0 and 0 or record.tastyfishBefore or before
    if not total or total <= before then return end
    local count = total - before
    if count <= (record.tastyfishJournal or 0) then return end
    record.tastyfishBefore, record.tastyfishJournal = before, count
    Journey.Revise(journey, "worldMoments", record)
end

local function KeepNativeTotal(journey, record, through)
    local total = 0
    local stop = math.min(through + 1, record.t + SAME_TOURNAMENT)
    for _, work in ipairs(Journey.Range(journey, "workmanship", record.t - 2, stop)) do
        if work.kind == "fish" and work.itemID == TASTYFISH and not (work.custom or work.customOf or work.inserted) then
            total = total + (work.quantity or 0)
        end
    end
    if total > (record.tastyfishNative or 0) then
        record.tastyfishNative = total
        Journey.Revise(journey, "worldMoments", record)
    end
end

function WorldMoments.FishingCount(record)
    return math.max(record.tastyfishNative or 0, record.tastyfishJournal or 0)
end

function WorldMoments.CoversFishingCatch(work, moments)
    if work.kind ~= "fish" or work.itemID ~= TASTYFISH then return end
    for _, record in ipairs(moments or {}) do
        if record.kind == "fishingExtravaganza" and record.state == "fished"
            and work.t >= record.t - 2 and work.t - record.t < SAME_TOURNAMENT
            and not (record.custom or record.customOf or record.inserted)
            and WorldMoments.FishingCount(record) > 0 then return true end
    end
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
                and not (record.customOf or record.inserted) then known = record; break end
        end
        if not known then
            -- The original route already supplies the sitting.
            catch.kind, catch.state, catch.source = "fishingExtravaganza", "fished", "catchJournal"
            known = Journey.Append(journey, "worldMoments", catch, { mapID = STRANGLETHORN })
        end
        if known and not known.custom and catch.itemID == TASTYFISH and ns.Now() - catch.t < 6 * ns.DAY then
            -- The lifetime count belongs to one tournament only when the
            -- character's first catch was in that tournament.
            local total = JournalTotal(journal)
            if total then KeepJournalTotal(journey, known, total, 0) end
        end
    end
end

local function SpentBelowWinningCatch(record)
    return type(record.tastyfishLeft) == "number" and record.tastyfishLeft < WINNING_CATCH
end

local function Close(state)
    if active ~= state or Journey.Kept() ~= state.journey then return end
    local now = ns.Now()
    local minute, opens, poolsClose = ContestWindow(now)
    if not minute or math.abs(opens - state.opens) >= 60 then active = nil; return end
    if minute <= HAND_INS_CLOSE then
        ns.After((HAND_INS_CLOSE + 1 - minute) * 60, function() Close(state) end)
        return
    end
    active = nil
    local earlier = FishingMoment(state.journey, now, "result", state.opens)
    local payout = FishingMoment(state.journey, now, "cashed", state.opens, true)
    local catch = FishingMoment(state.journey, math.min(now, poolsClose), "fished", state.opens)
    if not (catch or payout) or earlier and (earlier.state == "won" or earlier.state == "closed") then return end
    for _, quest in ipairs(Journey.Range(state.journey, QUESTS, state.opens, now + 1)) do
        if quest.questID == MASTER_ANGLER and quest.state == "turnedIn"
            and not (quest.inserted or quest.customOf) then return end
    end
    -- This query is read only during the same weekly contest's close.
    -- An unreadable answer records the gap instead of claiming a non-win.
    local completed = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    local flag = completed and ns.Plain(completed(MASTER_ANGLER))
    -- Spending spare fish can leave enough to hand in. Only a payout that
    -- leaves less than the entry requirement supports a probable non-win.
    local consolation = payout and SpentBelowWinningCatch(payout)
    local result = flag == true and "won" or flag == false and "closed" or consolation and "likelyLost" or "unconfirmed"
    local cashOutAt = payout and payout.t
    if earlier then
        if result == earlier.state then return end
        earlier.state, earlier.cashOutAt = result, cashOutAt
        Journey.Retime(state.journey, "worldMoments", earlier, now)
        Journey.Revise(state.journey, "worldMoments", earlier)
    else
        local anchor = catch or payout
        WorldMoments.Add(state.journey, { kind = "fishingExtravaganza", state = result, t = now,
            caughtAt = catch and catch.t, itemID = anchor.itemID, cashOutAt = cashOutAt }, {})
    end
end

local function ScheduleResult(journey, record)
    if not record or (active and active.record == record) then return end
    local minute, opens, poolsClose = ContestWindow(ns.Now())
    if not minute or record.t < opens or (record.state ~= "cashed" and record.t > poolsClose) then return end
    local state = { journey = journey, record = record, opens = opens }
    active = state
    -- Allow the Booty Bay hand-in window as well as the fishing window.
    ns.After(math.max(1, (HAND_INS_CLOSE + 1 - minute) * 60), function() Close(state) end)
end

function WorldMoments.FishingCashOut(journey, at, where, paid, remaining)
    local _, opens, poolsClose = ContestWindow(at)
    local catch = opens and FishingMoment(journey, math.min(at, poolsClose), "fished", opens)
    local prior = FishingMoment(journey, at, "cashed", at - 10, true)
    if prior and ns.DayStart(prior.t) == ns.DayStart(at) then
        prior.tastyfishSpent = prior.tastyfishSpent + paid
        prior.tastyfishLeft = remaining
        Journey.Revise(journey, "worldMoments", prior)
    else
        prior = WorldMoments.Add(journey, { kind = "fishingExtravaganza", state = "cashed", t = at,
            caughtAt = catch and catch.t, itemID = TASTYFISH, tastyfishSpent = paid, tastyfishLeft = remaining }, where)
    end
    ScheduleResult(journey, catch or prior)
end

local function Fish(journey, itemID, at, where)
    local record = FishingMoment(journey, at, "fished") or WorldMoments.Add(journey,
        { kind = "fishingExtravaganza", state = "fished", itemID = itemID, t = at }, where)
    ScheduleResult(journey, record)
    return record
end

ns.On("SD_OWN_FISH_CAUGHT", function(_, journey, itemID, at, where)
    if not TOURNAMENT_FISH[itemID] then return end
    local record = Fish(journey, itemID, at, where)
    if record and itemID == TASTYFISH then KeepNativeTotal(journey, record, at) end
end)

function WorldMoments.FishingLogCatch(journey, itemID, at, map, journal)
    if not TOURNAMENT_FISH[itemID] or map ~= STRANGLETHORN then return end
    local record = Fish(journey, itemID, at, { mapID = map })
    local total = itemID == TASTYFISH and JournalTotal(journal)
    if record and total then KeepJournalTotal(journey, record, total, total - 1) end
end

function WorldMoments.ResumeFishing(journey, journal)
    local now = ns.Now()
    local minute, opens, poolsClose = ContestWindow(now)
    local record = minute and FishingMoment(journey, math.min(now, poolsClose), "fished", opens)
    if record then
        KeepNativeTotal(journey, record, now)
        if journal and record.tastyfishBefore then
            local total = JournalTotal(journal)
            if total then KeepJournalTotal(journey, record, total, record.tastyfishBefore) end
        end
    end
    if minute then ScheduleResult(journey, record or FishingMoment(journey, now, "cashed", opens)) end
end

ns.On("PLAYER_ENTERING_WORLD", function()
    local journey = Journey.Kept()
    if journey and not ns.dbReadOnly then WorldMoments.ResumeFishing(journey) end
end)

ns.On("PLAYER_LOGOUT", function() active = nil end)
ns.On("SD_SETTING_CHANGED", function(_, key, value)
    if key == "keepRoute" and not value then active = nil end
end)

-- QuestSort ID from the Forever quest data. A generic seasonal sort does
-- not identify an event, even when an announcement was recently heard.
local FAIR_SORT = -364
local FAIR_NPCS = { [14828] = true, [14829] = true, [14833] = true, [14841] = true }
local QUEST_FOR = {
    winterVeil = L["the Feast of Winter Veil##event"],
    lunarFestival = L["the Lunar Festival##event"],
    newYearFireworks = L["the New Year fireworks##event"],
    loveIsInTheAir = L["Love is in the Air##event"],
    childrensWeek = L["Children’s Week##event"],
    midsummer = L["the Midsummer Fire Festival##event"],
    harvestFestival = L["the Harvest Festival##event"],
    hallowsEnd = L["Hallow’s End##event"],
    gurubashi = L["the Gurubashi Arena contest##event"],
    warEffort = L["the Ahn’Qiraj War Effort##event"],
    scourge = L["the Scourge Invasion##event"],
    abyssalCouncil = L["the Abyssal Council investigation##event"],
    plaguelandsTowers = L["the Eastern Plaguelands tower defence##event"],
    silithyst = L["the Silithyst competition##event"],
}

ns.On("SD_OWN_QUEST_HAND_IN_RECORDED", function(_, journey, record)
    if ns.dbReadOnly or Journey.Kept() ~= journey or record.state ~= "turnedIn" then return end
    if record.questID == MASTER_ANGLER then
        if active and active.journey == journey then active = nil end
        local close = FishingMoment(journey, record.t, "result")
        if close then
            close.state = "superseded"
            Journey.Revise(journey, "worldMoments", close)
        end
        return
    end
    local event = WorldMoments.EventQuest[record.questID]
    if not event and FAIR_NPCS[record.handInNpcID] and (record.mapID == 1429 or record.mapID == 1412) then
        event = "darkmoon"
    end
    if not event and ns.QuestieBridge.QuestSort(record.questID) == FAIR_SORT then
        record.eventQuestSort = FAIR_SORT
        event = "darkmoon"
    end
    if event then
        record.worldEvent = event
        Journey.Revise(journey, QUESTS, record)
    end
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
        local event = record.worldEvent or record.eventQuestSort == FAIR_SORT and "darkmoon"
        local eventName = WorldMoments.EventNames[event]
        if not eventName then return end
        local title = Text.Written(record.title)
        if title == "" then
            -- The event and quest share a name on these hand-ins.
            if event ~= "masquerade" and event ~= "darrowshire" and event ~= "bloodmaster" then return end
            title = eventName
        end
        local occasion = QUEST_FOR[event]
        local line = Fmt(L["I turned in “%s”."], title)
        local questName = title:gsub("’", "'")
        local sameName = questName == eventName:gsub("’", "'")
            or ns.Locale.Is("enUS") and questName:gsub("^The ", "") == eventName
        if not sameName and title ~= occasion then
            if event == "darkmoon" then
                line = Fmt(L["I turned in “%s” for the Darkmoon Faire."], title)
            elseif occasion then
                line = Fmt(L["I turned in “%1$s” for %2$s."], title, occasion)
            end
        end
        local claim = Text.Narrative.Claim("quest.event-hand-in", "recorded-event-quest", record.t, line,
            { { record = record, fields = { "t", "questID", "cycle", "title", "state", "worldEvent", "eventQuestSort",
                "handInNpcID", "mapID" } } }, { quest = record.questID, cycle = record.cycle, event = event })
        -- Use the ordinary quest's story ID and source. The event version
        -- can lead on a quiet hand-in; richer quest beats retain priority.
        return { id = id, text = line, title = title, claims = { claim } }
    end),
})
