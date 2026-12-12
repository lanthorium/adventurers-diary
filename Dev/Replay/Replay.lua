-- Replay through Adventurers Diary's TOC, native event adapters and book reader.
-- Only the client's API values and clock are simulated.
local Replay = {}

local function timerClock(mock, epoch)
    local now, pending, fired = 0, {}, 0
    local function schedule(delay, callback, period)
        local t = { due = now + math.ceil(delay * 1000), callback = callback, period = period }
        function t:Cancel() self.cancelled = true end
        pending[#pending + 1] = t
        return t
    end
    C_Timer = {
        After = function(delay, fn) schedule(delay, fn) end,
        NewTicker = function(delay, fn)
            assert(delay > 0, "ticker interval must be positive")
            return schedule(delay, fn, delay)
        end,
    }
    local function set(at)
        now = at
        mock.now, mock.monotonic = epoch + math.max(0, math.floor(at / 1000)), 3600 + at / 1000
    end
    local function drain(untilTime, inclusive, loading)
        if loading then set(untilTime); return end
        while true do
            local index, nextTimer
            for i = #pending, 1, -1 do
                if pending[i].cancelled then table.remove(pending, i) end
            end
            for i, t in ipairs(pending) do
                if (t.due < untilTime or inclusive and t.due == untilTime)
                    and (not nextTimer or t.due < nextTimer.due) then
                    index, nextTimer = i, t
                end
            end
            if not nextTimer then break end
            table.remove(pending, index)
            set(math.max(now, nextTimer.due))
            fired = fired + 1
            assert(fired <= 500000, "replay timer limit exceeded")
            nextTimer.callback(nextTimer)
            if nextTimer.period and not nextTimer.cancelled then
                nextTimer.due = now + math.ceil(nextTimer.period * 1000)
                pending[#pending + 1] = nextTimer
            end
        end
        set(untilTime)
    end
    set(0)
    return drain
end

local function reading(ns, scenario, decisions)
    local diary = ns.UI.YourDiary
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage()
    local page = ns.UI.JourneyPage()
    if not page.recap then return {} end
    if not page.daily then diary.ToggleOrder() end
    local starts = {}
    for _, entry in ipairs(page.recap.entries) do
        if entry.kind == "day" then
            for _, outing in ipairs(entry.outings or {}) do
                local dated = ns.JourneyDays and ns.JourneyDays.ChapterDate(entry, outing) or outing
                starts[#starts + 1] = dated.from
            end
        end
    end
    table.sort(starts)

    local copied
    local oldPopup = StaticPopup_Show
    StaticPopup_Show = function(kind, ...)
        if kind ~= "ADVENTURERS_DIARY_COPY_OUTING" and kind ~= "SOCIAL_DIARY_COPY_OUTING" then
            return oldPopup(kind, ...)
        end
        return { EditBox = { SetMultiLine = function() end, SetFocus = function() end,
            HighlightText = function() end, SetText = function(_, text) copied = text end } }
    end

    local output = {}
    local function copy()
        copied = nil
        local entry = page.recap.entries[page.open]
        local trace = decisions and decisions.New(ns)
        local action = assert(diary.OutingCopyItem(page, entry, nil, trace), "outing has no copy action")
        local reading = action.action()
        return copied, copied and type(reading) == "table" and reading or nil, trace
    end

    local function evidence()
        local result = {}
        local entry = page.recap.entries[page.open]
        local include = diary.OutingCopyDateFilter
            and diary.OutingCopyDateFilter(entry, entry.outings and entry.outings[page.piece])
        for _, row in ipairs(page.items) do
            local rendered = row.detailEvidence or row.publishedBlock
            if rendered and rendered.text and rendered.claims and (not include or include(row)) then
                local claims = {}
                for _, claim in ipairs(rendered.claims) do
                    local bound = #(claim.sources or {}) > 0
                    for _, source in ipairs(claim.sources or {}) do
                        local fact = claim.knowledge and ns.History.ResolveAt(ns.ownGUID, source.ref, claim.knowledge)
                        if not fact or fact.knownFrom ~= source.version then bound = false end
                    end
                    claims[#claims + 1] = { predicate = claim.predicate, bound = bound,
                        words = rendered.text:sub(claim.first, claim.last) }
                end
                result[#result + 1] = { text = rendered.text, claims = claims }
            end
        end
        return result
    end

    for _, at in ipairs(starts) do
        assert(diary.OpenOutingAt(at), "cannot open outing at " .. at)
        local closeDetails
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" and page.outingDetails
                and (not row.detailScope or page.outingDetails == row.detailScope) then
                closeDetails = row.action
                break
            end
        end
        if closeDetails then closeDetails() end
        local main, reading, trace = copy()
        local mainEvidence = evidence()
        local details
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then
                row.action()
                local expanded, _, expandedTrace = copy()
                details, trace = expanded, expandedTrace
                break
            end
        end
        if decisions or main or details then
            output[#output + 1] = { at = at, main = main, reading = reading, expanded = details,
                mainEvidence = mainEvidence, evidence = evidence(), decisionTrace = trace and trace:Finish() }
        end
    end
    StaticPopup_Show = oldPopup
    return output
end

local function historyRows(ns, domain)
    local rows, cursor = {}, nil
    if not ns.History then return rows end
    repeat
        local page = ns.History.Query(ns.ownGUID, { domain = domain, checkpoint = false, cursor = cursor })
        assert(page.status == "complete" or page.status == "pending", "owner history could not be read: " .. domain)
        for _, row in ipairs(page.rows) do rows[#rows + 1] = row end
        cursor = page.cursor
    until not cursor
    return rows
end

local function scenarioEvidence(ns, journey)
    local report = { instances = {}, matches = {}, levels = {}, worldPvP = {}, gathering = {}, creatures = {}, travels = {} }
    report.questObjectiveObservations = journey and journey.questObjectiveObservations or {}
    for _, row in ipairs(ns.Journey.List(journey, "travels")) do
        report.travels[#report.travels + 1] = { id = row.diaryRecordID, from = row.from, to = row.t,
            origin = row.origin, arrival = row.arrival, continuous = row.continuous, landmark = row.landmark,
            continues = row.continues, mode = row.mode }
    end
    for _, visit in ipairs(ns.Instances.All() or {}) do
        local row = { name = visit.name, id = visit.instanceID, kind = visit.instanceType,
            pulls = {}, defeats = 0, successes = 0, loot = #(visit.loot or {}) }
        for _, pull in ipairs(visit.pulls or {}) do
            local outcome = ns.Instances.PullOutcome and ns.Instances.PullOutcome(pull) or pull.outcome
            row.pulls[#row.pulls + 1] = { id = pull.id, name = pull.name, outcome = outcome, groupDown = pull.groupDown }
            if pull.groupDown then row.defeats = row.defeats + 1 end
            if outcome == "success" or pull.killed then row.successes = row.successes + 1 end
        end
        report.instances[#report.instances + 1] = row
    end
    for _, match in ipairs(ns.Matches and ns.Matches.All(ns.ownGUID) or {}) do
        report.matches[#report.matches + 1] = { id = match.map, name = match.mapName, winner = match.winner,
            duration = match.duration, state = match.state }
    end
    for level, record in pairs(journey and journey.levels or {}) do
        report.levels[#report.levels + 1] = { level = level, at = record.at, mapID = record.mapID }
    end
    table.sort(report.levels, function(a, b) return a.level < b.level end)
    for _, mark in ipairs(journey and journey.marks or {}) do
        if mark.kind == "fight" then
            report.worldPvP[#report.worldPvP + 1] = { time = mark.t, mapID = mark.mapID, outcome = mark.outcome }
        end
    end
    for _, row in ipairs(historyRows(ns, "gathering")) do
        local record = row.record
        report.gathering[#report.gathering + 1] = { time = row.at, yield = record.yield }
    end
    for _, row in ipairs(historyRows(ns, "creatures")) do
        local record = row.record
        if #(record.loot or {}) > 0 then
            local name
            for _, subject in ipairs(row.subjects or {}) do
                if subject.kind == "creature" then name = subject.label; break end
            end
            report.creatures[#report.creatures + 1] = { name = name, time = row.at,
                offers = #record.loot, receipts = #(record.lootReceipts or {}) }
        end
    end
    return report
end

-- The generated trace owns its calendar. Existing recorder replays still use
-- the mock's host-local clock. Convert local calendar tables without host DST.
function Replay.SetCalendar(mock, utcOffset)
    local offset = utcOffset * 60
    date = function(format, stamp)
        format = format or "%c"
        if format:sub(1, 1) == "!" then return os.date(format, stamp or mock.now) end
        return os.date("!" .. format, (stamp or mock.now) + offset)
    end
    time = function(value)
        if not value then return mock.now end
        local year = value.year + math.floor((value.month - 1) / 12)
        local month = (value.month - 1) % 12 + 1
        if month <= 2 then year = year - 1 end
        local era = math.floor(year / 400)
        local y = year - era * 400
        local m = (month + 9) % 12
        local days = era * 146097 + y * 365 + math.floor(y / 4) - math.floor(y / 100)
            + math.floor((153 * m + 2) / 5) + value.day - 1 - 719468
        return (((days * 24 + (value.hour or 12)) * 60 + (value.min or 0)) * 60 + (value.sec or 0)) - offset
    end
end

function Replay.Run(trace, addonRoot, toolRoot, client, beforeReading, traceDecisions)
    local mock = client or dofile(toolRoot .. "/tests/wowmock.lua")
    mock.Reset()
    local fixture = dofile(toolRoot .. "/tests/fixtures.lua")
    local player = fixture.Like(fixture.SELF, {})
    local scenario = trace.identity ~= nil
    if scenario then
        local name, faction, class, classID, race, raceID = unpack(trace.identity)
        player.guid, player.name, player.fullName = "Player-9999-00000000", { name }, { name }
        player.faction, player.class, player.race = { faction, faction }, { class, class, classID }, { race, race == "Undead" and "Scourge" or race, raceID }
        Replay.SetCalendar(mock, trace.utcOffset)
    end
    mock.SetUnit("player", player)
    local clock = timerClock(mock, trace.epoch)
    local titles, zoneState = {}, nil
    local group, groupUnits, companions = {}, {}, {}
    local recipes, itemTraits, trade, tradeCursor, recap = {}, {}, nil, nil, nil
    local questItems = {}
    local function gameItem(id, name, quality)
        if name then
            local colour = quality and ("|cnREPLAY_IQ%d:"):format(quality) or ""
            return ("%s|Hitem:%d::::::::::::|h[%s]|h"):format(colour, id, name)
        end
    end
    local function companionName(id)
        if scenario then return "Marel" .. string.char(97 + (id - 1) % 26)
            .. string.char(97 + math.floor((id - 1) / 26) % 26) end
        return "Companion", tostring(id)
    end
    local function playerAlias(id)
        local guid = ("Player-9999-%08X"):format(id)
        companions[id] = guid
        return guid
    end
    if scenario or trace.version == "SDR4" or trace.version == "SDR5" then
        -- Render synthetic chat with matching templates, independently from
        -- the recorder's client locale and any original chat wording.
        LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %s.", "You receive loot: %sx%d."
        LOOT_ITEM, LOOT_ITEM_MULTIPLE = "%s receives loot: %s.", "%s receives loot: %sx%d."
        LOOT_ITEM_CREATED_SELF, LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %s.", "You create: %sx%d."
        C_TradeSkillUI = setmetatable({
            GetRecipeInfo = function(id)
                local r = recipes[id]
                if r then return { name = r.name, learned = r.learned } end
            end,
            GetRecipeOutputItemData = function(id)
                local r = recipes[id]
                if r then return { itemID = r.itemID } end
            end,
            GetProfessionInfoByRecipeID = function(id)
                local r = recipes[id]
                if r then return { professionName = r.profession, professionID = r.skill } end
            end,
        }, { __index = C_TradeSkillUI })
        C_Item = setmetatable({
            GetItemMaxStackSizeByID = function(id) if itemTraits[id] then return itemTraits[id].maximum end end,
            IsEquippableItem = function(id) if itemTraits[id] then return itemTraits[id].equippable end end,
            DoesItemExist = function(location)
                return location ~= nil and (location == tradeCursor or questItems[location] ~= nil)
            end,
            GetItemGUID = function(location)
                if tradeCursor and location == tradeCursor then return tradeCursor.guid end
                local item = questItems[location]
                return item and item.guid
            end,
            GetItemLink = function(location) return location == tradeCursor and tradeCursor and tradeCursor.link end,
        }, { __index = C_Item })
        C_Cursor = { GetCursorItem = function() return tradeCursor end }
        for slot = 1, 6 do _G["TradePlayerItem" .. slot .. "ItemButton"] = CreateFrame("Button") end
        local function tradeSide(side)
            return function(slot)
                local item = trade and trade[side][slot]
                if item then return item.name, nil, item.quantity end
            end, function(slot)
                local item = trade and trade[side][slot]
                if item then return gameItem(item.id, item.name) end
            end
        end
        GetTradePlayerItemInfo, GetTradePlayerItemLink = tradeSide("given")
        GetTradeTargetItemInfo, GetTradeTargetItemLink = tradeSide("received")
        GetPlayerTradeMoney = function() return trade and trade.moneyGiven end
        GetTargetTradeMoney = function() return trade and trade.moneyReceived end
        C_DeathRecap = { GetRecapEvents = function(id) if id == nil then return recap end end }
    end
    local questLog = setmetatable({}, { __index = C_QuestLog })
    C_QuestLog = questLog
    questLog.GetNumQuestLogEntries = function() if mock.quests then return #mock.quests, #mock.quests end end
    local info, objectives = questLog.GetInfo, questLog.GetQuestObjectives
    questLog.GetInfo = function(i) if mock.quests then return info(i) end end
    questLog.GetQuestObjectives = function(id) if mock.quests then return objectives(id) end end
    questLog.GetTitleForQuestID = function(id) return titles[id] end
    IsInInstance = function()
        if zoneState.instanceType then return mock.inInstance, zoneState.instanceType end
    end
    local difficultyID, difficultyName
    local rewards, offer, notes, locations = nil, nil, {}, {}
    GetInstanceInfo = function()
        return mock.instanceName, mock.instanceType, difficultyID, difficultyName, nil, nil, nil, mock.instanceID
    end
    UnitIsDeadOrGhost = function(unit)
        local member = groupUnits[unit]
        if unit == "player" or (member and member.id == 0) then return zoneState.dead end
        if member then return member.dead end
    end
    UnitIsGhost = function() return zoneState.ghost end
    GetLocale = function() return trace.locale or "enUS" end
    GetBuildInfo = function() return nil, trace.build, nil, 16001 end
    mock.mapRects, mock.mapTypes, mock.mapParents, mock.mapNames = {}, {}, {}, {}

    if trace.version ~= "SDR1" then
        IsInGroup = function() return group.grouped end
        IsInRaid = function() return group.raid end
        GetNumGroupMembers = function() return group.size end
        local visible, guild = UnitIsVisible, UnitIsInMyGuild
        UnitIsVisible = function(unit)
            local member = groupUnits[unit]
            if member then return member.visible end
            return visible(unit)
        end
        UnitIsInMyGuild = function(unit)
            local member = groupUnits[unit]
            if member then return member.guild end
            return guild(unit)
        end
    end

    if scenario then
        local containerInfo = C_Container.GetContainerItemInfo
        C_Container.GetContainerItemInfo = function(bag, slot)
            local info = containerInfo(bag, slot)
            local item = bag == 0 and questItems[locations[slot]]
            if item then info.stackCount = item.quantity end
            return info
        end
        ItemLocation = {
            CreateFromBagAndSlot = function(_, bag, slot)
                if bag == 0 then return locations[slot] end
            end,
        }
        local eventValid = C_EventUtils and C_EventUtils.IsEventValid
        C_EventUtils = { IsEventValid = function(event)
            if event == "QUEST_LOOT_RECEIVED" then return true end
            if eventValid then return eventValid(event) end
        end }
        GetQuestID = function() return rewards end
        -- Observe the after-hook used by the production group-loot capture.
        local oldHook = hooksecurefunc
        LootSlot = function() end
        hooksecurefunc = function(target, method, callback)
            if target == "LootSlot" then
                local previous = LootSlot
                LootSlot = function(...)
                    previous(...)
                    method(...)
                end
            elseif oldHook then
                oldHook(target, method, callback)
            end
        end
        GetNumLootItems = function() return offer and not offer.cleared and 1 or 0 end
        GetLootSlotLink = function(slot) if offer and not offer.cleared and slot == 1 then return offer.link end end
        GetLootSlotInfo = function(slot)
            if offer and not offer.cleared and slot == 1 then return nil, offer.name, offer.quantity, nil, offer.quality, false end
        end
        GetLootSourceInfo = function(slot)
            if offer and not offer.cleared and slot == 1 then return offer.source, offer.quantity end
        end
    end

    local function creature(id, spawn)
        return ("Creature-0-1-1-0-%d-%08X"):format(id, spawn)
    end
    local function object(id, spawn)
        return ("GameObject-0-1-1-0-%d-%08X"):format(id, spawn)
    end

    local function observe(observation, at)
        local a, name = observation.args, observation.name
        if name == "difficulty" then
            difficultyID, difficultyName = a[1], a[2]
        elseif name == "encounter" then
            if a[5] == "start" then
                mock.fire("ENCOUNTER_START", a[1], a[2], a[3], a[4])
            else
                local outcomes = { success = 1, failure = 0 }
                mock.fire("ENCOUNTER_END", a[1], a[2], a[3], a[4], outcomes[a[5]])
            end
        elseif name == "reward" then
            rewards = a[1]
            mock.SetUnit("questnpc", { guid = creature(a[2], 1), name = { a[3] }, isPlayer = false })
            mock.fire("QUEST_COMPLETE")
        elseif name == "craft-receipt" then
            local template = a[3] > 1 and LOOT_ITEM_CREATED_SELF_MULTIPLE or LOOT_ITEM_CREATED_SELF
            mock.fire("CHAT_MSG_LOOT", template:format(gameItem(a[1], a[2]), a[3]))
        elseif name == "quest-loot" then
            local link = gameItem(a[2], a[3])
            mock.fire("QUEST_LOOT_RECEIVED", a[1], link, a[4])
            if a[5] == 1 then
                local bag = mock.bags[0]
                local slot = #bag + 1
                local location = {}
                local guid = ("Item-REPLAY-%08X"):format(slot)
                locations[slot] = location
                questItems[location] = { guid = guid, quantity = a[4] }
                local gear = a[6] == "gear"
                itemTraits[a[2]] = { equippable = gear }
                if gear then mock.itemInfo[a[2]] = { equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 3 } end
                bag[slot], bag.size = { link = link, quality = 1 }, math.max(slot, bag.size)
                mock.fire("BAG_UPDATE_DELAYED")
            end
        elseif name == "kill" then
            local npc = a[2] == "npc"
            local guid = npc and creature(a[3], a[6] or 1) or ("Player-9998-%08X"):format(a[3])
            local faction = player.faction[1] == "Alliance" and "Horde" or "Alliance"
            local unitName = a[4]
            if not npc then unitName = "Rivalthorn" .. string.char(97 + a[3] % 26) end
            mock.SetUnit("target", { guid = guid, name = { unitName }, level = a[5], isPlayer = not npc,
                faction = not npc and { faction, faction } or nil })
            mock.fire("PARTY_KILL", a[1] == 0 and player.guid or playerAlias(a[1]), guid)
            mock.SetUnit("target", nil)
        elseif name == "gather" then
            local cast = ("Cast-0-1-1-0-%d-%08X"):format(a[2], a[1])
            mock.SetUnit("softinteract", { guid = object(a[4], a[5]), name = { a[3] }, isPlayer = false })
            mock.fire("UNIT_SPELLCAST_SENT", "player", a[3], cast, a[2])
            mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", cast, a[2])
        elseif name == "loot-open" then
            local source = (a[6] == "node" and object or creature)(a[1], a[2])
            offer = { source = source, link = gameItem(a[3], a[4], a[7]), name = a[4], quantity = a[5], quality = a[7] }
            mock.fire("LOOT_READY", true)
            mock.fire("LOOT_OPENED", true, false)
        elseif name == "loot-take" and offer then
            LootSlot(1)
            offer.cleared = true
            mock.fire("LOOT_SLOT_CLEARED", 1)
        elseif name == "loot-close" then
            mock.fire("LOOT_CLOSED")
            offer = nil
            mock.SetUnit("softinteract", nil)
        elseif name == "match-active" then
            mock.fire("PVP_MATCH_ACTIVE")
        elseif name == "match-complete" then
            mock.fire("PVP_MATCH_COMPLETE", a[1], a[2])
        elseif name == "note" then
            notes[#notes + 1] = { atMs = at, activity = a[1], observation = a[2] }
        end
    end

    local function applyState(s)
        zoneState = s
        mock.mapID, mock.zone, mock.subZone = s.mapID, s.zone, s.subZone
        mock.position = s.x and s.y and { x = s.x, y = s.y } or nil
        mock.world = s.worldX and s.worldY and s.worldInstance
            and { x = s.worldX, y = s.worldY, inst = s.worldInstance } or nil
        if s.mapID and s.zone and s.instanceType == "none" then
            mock.mapNames[s.mapID] = s.zone
        end
        mock.resting, mock.afk, mock.onTaxi, mock.feigning, mock.inCombat = s.resting, s.afk, s.taxi, s.feign, s.combat
        mock.dead, mock.ghost = s.dead, s.ghost
        mock.inInstance = s.instanceType ~= nil and s.instanceType ~= "none"
        mock.instanceType, mock.instanceID, mock.instanceName = s.instanceType, s.instanceID, s.instanceName
        if not mock.inInstance then difficultyID, difficultyName = nil, nil end
        player.level = s.level
    end

    local function applyLog(log)
        mock.quests = log
        for _, quest in ipairs(log or {}) do
            if quest.title then titles[quest.questID] = quest.title end
        end
    end

    local function applyGroup(snapshot)
        for unit in pairs(groupUnits) do mock.SetUnit(unit, nil) end
        group, groupUnits = snapshot, {}
        local prefix = group.raid and "raid" or "party"
        for _, member in ipairs(group.members) do
            local unit = prefix .. member.slot
            groupUnits[unit] = member
            if member.id == 0 then
                mock.units[unit] = player
            else
                local guid = playerAlias(member.id)
                mock.SetUnit(unit, { guid = guid, name = { companionName(member.id) },
                    level = member.level, class = { nil, member.class, member.classID } })
            end
        end
    end

    local function fire(frame)
        local event, args = frame.event, frame.args
        if frame.title and (event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN") then
            local questID = args[event == "QUEST_ACCEPTED" and frame.n or 1]
            if questID then titles[questID] = frame.title end
        end
        mock.fire(event, unpack(args, 1, frame.n))
        if event == "QUEST_TURNED_IN" and rewards then
            rewards = nil
            mock.SetUnit("questnpc", nil)
            mock.fire("QUEST_FINISHED")
        end
    end

    local function fireTrade(snapshot)
        trade = snapshot
        local event = trade.event
        if event == "TRADE_SHOW" then
            mock.SetUnit("NPC", { guid = playerAlias(trade.partner), name = { "Companion", tostring(trade.partner) } })
            mock.fire(event)
        elseif event == "TRADE_ACCEPT_UPDATE" then
            mock.fire(event, trade.accepted, trade.otherAccepted)
        elseif event == "TRADE_PLAYER_ITEM_CHANGED" then
            local offered = trade.slot and trade.given[trade.slot]
            if offered and offered.copy then
                local button = _G["TradePlayerItem" .. trade.slot .. "ItemButton"]
                local click = button:GetScript("PreClick")
                tradeCursor = { guid = ("Item-REPLAY-%08X"):format(offered.copy), link = gameItem(offered.id, offered.name) }
                if click then click(button, "LeftButton", false) end
            end
            mock.fire(event, trade.slot)
            tradeCursor = nil
        elseif event == "UI_INFO_MESSAGE" then
            mock.fire(event, trade.outcome == 1 and (LE_GAME_ERR_TRADE_COMPLETE or 251) or (LE_GAME_ERR_TRADE_CANCELLED or 250))
            trade = nil
            mock.SetUnit("NPC", nil)
        else
            mock.fire(event)
        end
    end

    applyState(trace.frames[1].state)
    -- Supply startup handlers with the initial snapshots. Older and manual
    -- recordings begin in a usable world, so settle them against that
    -- baseline. Automatic ones begin at world entry and settle during replay.
    for i = 2, #trace.frames do
        local frame = trace.frames[i]
        if frame.at ~= 0 or (frame.kind ~= "Q" and frame.kind ~= "G") then break end
        if frame.kind == "Q" then applyLog(frame.log) end
        if frame.kind == "G" then applyGroup(frame.group) end
    end
    if not trace.enteredWorld then clock(-3000, false) end
    local logs = {}
    DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    geterrorhandler = function() return function(err) logs[#logs + 1] = err end end
    local ns = mock.LoadAddon(addonRoot)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen = true
    ns.db.settings.keepRoute = true
    mock.fire("PLAYER_LOGIN")
    -- The opening snapshot cannot distinguish login from reload or a manual
    -- start. Initialise the addon as on reload without creating a login fact.
    mock.fire("PLAYER_ENTERING_WORLD", false, true)

    clock(0, true)
    local timestamp, loading
    for _, frame in ipairs(trace.frames) do
        if timestamp ~= frame.at then
            if timestamp then clock(timestamp, true, loading) end
            clock(frame.at, false, loading)
            timestamp = frame.at
        end
        if frame.kind == "S" then
            applyState(frame.state)
        elseif frame.kind == "Q" then
            applyLog(frame.log)
        elseif frame.kind == "G" then
            applyGroup(frame.group)
        elseif frame.kind == "W" then
            local r = frame.recipe
            recipes[r.id] = r
            mock.fire("TRADE_SKILL_CRAFT_BEGIN", r.id)
        elseif frame.kind == "C" then
            local c = frame.craft
            itemTraits[c.itemID] = c
            mock.fire("TRADE_SKILL_ITEM_CRAFTED_RESULT", { itemID = c.itemID, hyperlink = gameItem(c.itemID, c.name),
                quantity = c.quantity, itemGUID = c.copy and ("Item-REPLAY-%08X"):format(c.copy), operationID = c.operationID })
        elseif frame.kind == "T" then
            fireTrade(frame.trade)
        elseif frame.kind == "P" then
            local item = frame.loot
            local link = gameItem(item.itemID, item.name, item.quality)
            local own = item.member == 0
            local guid = own and player.guid or playerAlias(item.member)
            local sender = own and player.name[1] or (scenario and companionName(item.member) or ("Companion " .. item.member))
            local message
            if own then
                message = (item.quantity > 1 and LOOT_ITEM_SELF_MULTIPLE or LOOT_ITEM_SELF):format(link, item.quantity)
            else
                message = (item.quantity > 1 and LOOT_ITEM_MULTIPLE or LOOT_ITEM):format(sender, link, item.quantity)
            end
            mock.fire("CHAT_MSG_LOOT", message, sender, "", "", "", "", 0, 0, "", 0, frame.at, guid)
        elseif frame.kind == "D" then
            recap = {}
            for _, hit in ipairs(frame.recap) do
                local guid, name = nil, hit.sourceName
                if hit.source == "npc" then guid = ("Creature-0-1-1-0-%d-%08X"):format(hit.npc, hit.actor)
                elseif hit.source == "player" then
                    guid = hit.actor == 0 and player.guid or playerAlias(hit.actor)
                    if hit.hasPlayerName then name = hit.actor == 0 and player.name[1] or ("Companion " .. hit.actor) end
                end
                recap[#recap + 1] = { timestamp = hit.timestamp, event = hit.event, destGUID = player.guid,
                    sourceGUID = guid, sourceName = name, spellName = hit.spellName,
                    environmentalType = hit.environmentalType, causedDeath = hit.causedDeath, overkill = hit.overkill }
            end
        elseif frame.kind == "X" then
            observe(frame.observation, frame.at)
        elseif frame.kind == "E" then
            fire(frame)
            if frame.event == "PLAYER_LEAVING_WORLD" then loading = true end
            if frame.event == "PLAYER_ENTERING_WORLD" then loading = false end
        end
    end
    clock(trace.duration, true, loading)

    if beforeReading then beforeReading(ns) end
    local decisions = (scenario or traceDecisions) and dofile(toolRoot .. "/Dev/Replay/Decisions.lua")
    local outings = reading(ns, scenario, decisions)
    assert(ns.JourneyCapture.status.errors == 0, ns.JourneyCapture.status.lastError)
    assert(#logs == 0, logs[1])
    local journey = ns.Journey.Mine()
    local groups, trades, loot, memberByGUID = {}, {}, {}, { [player.guid] = 0 }
    for id, guid in pairs(companions) do
        memberByGUID[guid] = id
        for order, row in ipairs(ns.Interactions.For(guid) or {}) do
            if row.type == "group_join" or row.type == "group_leave" then
                groups[#groups + 1] = { member = id, order = order, time = row.time, kind = row.type,
                    level = row.theirLevel, map = row.mapID, raid = row.context and row.context.raid,
                    guild = row.context and row.context.guild }
            elseif row.type == "trade" then
                trades[#trades + 1] = { member = id, time = row.time, context = row.context }
            end
        end
    end
    for _, visit in ipairs(ns.Instances.All() or {}) do
        for _, item in ipairs(visit.loot or {}) do
            local member = memberByGUID[item.guid]
            if member then loot[#loot + 1] = { time = item.time, itemID = item.itemID, member = member } end
        end
    end
    table.sort(loot, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        if a.member ~= b.member then return a.member < b.member end
        return a.itemID < b.itemID
    end)
    table.sort(groups, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        if a.member ~= b.member then return a.member < b.member end
        return a.order < b.order
    end)
    table.sort(trades, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        return a.context.tradeId < b.context.tradeId
    end)
    local deaths = {}
    for _, row in ipairs(historyRows(ns, "deathHistory")) do deaths[#deaths + 1] = row.record end
    table.sort(deaths, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return (a.id or 0) < (b.id or 0)
    end)
    return { outings = outings, quests = journey and journey.questEpisodes or {}, route = scenario and journey and ns.Journey.All(journey) or (journey and journey.segments),
        groups = groups, workmanship = journey and journey.workmanship or {}, trades = trades, loot = loot,
        deaths = deaths, scenarioNotes = notes, scenarioEvidence = scenario and scenarioEvidence(ns, journey),
        events = #trace.frames }
end

function Replay.Diary(result, expanded, markdown)
    local sections, day, lastSitting = {}, nil
    local function Start(date)
        sections[#sections + 1] = markdown and ("## " .. date) or date
    end
    for _, outing in ipairs(result.outings) do
        local reading = not expanded and outing.reading
        if reading then
            local breakBefore = day == reading.day and lastSitting and reading.firstSitting
                and lastSitting ~= reading.firstSitting
            if day ~= reading.day then
                day = reading.day
                Start(reading.date)
                if reading.heading then sections[#sections + 1] = reading.heading end
            end
            if breakBefore and markdown then sections[#sections + 1] = "* * *" end
            sections[#sections + 1] = (breakBefore and not markdown and "\n" or "") .. reading.text
            lastSitting = reading.lastSitting
        else
            local passage
            if expanded then passage = outing.expanded or (markdown and outing.main) else passage = outing.main end
            if passage then
                -- An older target checkout may supply only its clipboard string.
                day = nil
                sections[#sections + 1] = markdown and passage:gsub("^(.-)\n\n", "## %1\n\n", 1) or passage
            end
        end
    end
    return table.concat(sections, "\n\n")
end

function Replay.Markdown(result, expanded)
    local text = Replay.Diary(result, expanded, true)
    return text ~= "" and text .. "\n" or ""
end

function Replay.Facts(result)
    local lines = { "time\tquest\tcycle\tstate\tencounter\ttitle" }
    for _, q in ipairs(result.quests) do
        lines[#lines + 1] = table.concat({
            tostring(q.t), tostring(q.questID), tostring(q.cycle), tostring(q.state),
            q.encounter and tostring(q.encounter) or "", ((q.title or ""):gsub("[%c]", " ")),
        }, "\t")
    end
    return table.concat(lines, "\n") .. "\n"
end

function Replay.Groups(result)
    local lines = { "time\tmember\tinteraction\tlevel\tmap\traid\tguild" }
    for _, row in ipairs(result.groups) do
        lines[#lines + 1] = table.concat({ row.time, row.member, row.kind, row.level or "", row.map or "",
            row.raid and "yes" or "", row.guild and "yes" or "" }, "\t")
    end
    return table.concat(lines, "\n") .. "\n"
end

return Replay
