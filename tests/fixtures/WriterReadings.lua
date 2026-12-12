-- Replay one addon's reader against the fictional captures and real Copy action.
-- texluajit --luaonly tests/fixtures/WriterReadings.lua [--travel-sequence|--quest-delivery|--quest-passage|--quest-resumption|--westfall-chain] [addonRoot]
local Fixtures = {}

local function Capture(mock, run, beforeReading)
    local loadAddon, readings = mock.LoadAddon, {}
    mock.LoadAddon = function(...)
        local ns = loadAddon(...)
        local diary = ns.UI.YourDiary
        if beforeReading then
            local open = diary.OpenOutingAt
            diary.OpenOutingAt = function(...)
                beforeReading(ns)
                return open(...)
            end
        end
        local copyItem = diary.OutingCopyItem
        diary.OutingCopyItem = function(page, entry, ...)
            local item = copyItem(page, entry, ...)
            if item then
                local copy = item.action
                item.action = function()
                    local reading = { rows = {} }
                    local outing = entry.outings[page.piece]
                    local dated = outing and outing.multiDate and { rows = {} }
                    reading.dated = dated
                    local detailDate
                    local include = dated and diary.OutingCopyDateFilter and diary.OutingCopyDateFilter(entry, outing)
                    if dated and not include then
                        -- Older addon snapshots lack the shared date filter.
                        include = function(row)
                            if row.readBlock == "chapter-date" then return end
                            local at = row.publishedHeading and outing.from
                                or row.detailAt or row.readAt or row.copyAt or row.encounter and row.encounter.at
                            return at and ns.JourneyDays.DateOf(page.days, at) == entry.day
                        end
                    end
                    for _, row in ipairs(page.items) do
                        local deathDetail = row.expandedDetail and row.encounter and row.encounter.death and not row.action
                        if row.text and (row.note or row.copyContext or row.readBlock and not row.action
                            or row.publishedHeading or deathDetail) then
                            if row.expandedDetail and not reading.detailsStart then
                                reading.detailsStart = #reading.rows + 1
                            end
                            if row.expandedDetail and row.detailDate and row.detailDate ~= detailDate then
                                detailDate = row.detailDate
                                reading.rows[#reading.rows + 1] = detailDate
                            end
                            reading.rows[#reading.rows + 1] = row.text
                            if include and include(row) then
                                if row.expandedDetail and not dated.detailsStart then dated.detailsStart = #dated.rows + 1 end
                                dated.rows[#dated.rows + 1] = row.text
                            end
                        end
                    end
                    readings[#readings + 1] = reading
                    return copy()
                end
            end
            return item
        end
        return ns
    end
    local ok, result = pcall(run)
    mock.LoadAddon = loadAddon
    assert(ok, result)
    return result, readings
end

local CASES = {
    { key = "inCombat", label = "Wetlands with a linked objective and turn-in", turnedIn = true },
    { key = "lateObjective", label = "Wetlands with a late objective and turn-in", turnedIn = true },
    { key = "noHandIn", label = "Wetlands with a linked objective and no turn-in", turnedIn = false },
    { key = "lateNoHandIn", label = "Wetlands with a late objective and no turn-in", turnedIn = false },
}

local function Quest(root, mock, beforeReading, addonRoot, progressAt)
    local Trace = dofile(root .. "/Dev/Replay/Trace.lua")
    local Replay = dofile(root .. "/Dev/Replay/Replay.lua")
    local trace = Trace.Read(root .. "/Dev/Replay/Examples/QuestOuting.sdr")
    if progressAt then
        -- Move only the objective observations. Completion follows the fight
        -- in both variants so the scene can only be supported by partial progress.
        for i, frame in ipairs(trace.frames) do
            frame.order = i
            if frame.at == 50000 then frame.at = progressAt end
            if frame.at == 65000 then frame.at = 101000 end
        end
        table.sort(trace.frames, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.order < b.order
        end)
    end
    local replay, readings = Capture(mock, function()
        return Replay.Run(trace, addonRoot or root, root, mock)
    end, beforeReading)
    local outing = assert(#replay.outings == 1 and replay.outings[1], "expected the one Thorn Hill outing")
    return {
        key = "quest", label = "Surveying the Ridge", turnedIn = true,
        main = outing.main, expanded = outing.expanded, facts = Replay.Facts(replay), readings = readings,
        quests = replay.quests,
    }
end

function Fixtures.Quest(root, mock, beforeReading, addonRoot)
    return Quest(root, mock, beforeReading, addonRoot)
end

function Fixtures.PartialProgress(root, mock, addonRoot)
    local linked = Quest(root, mock, nil, addonRoot, 62000)
    -- The log event arrives 100 ms before the fight ends. Its delayed read
    -- happens 100 ms after the end, with no in-fight evidence for the change.
    local late = Quest(root, mock, nil, addonRoot, 69900)
    linked.key, linked.label = "partialInCombat", "Surveying the Ridge with partial progress read during the fight"
    late.key, late.label = "partialLate", "Surveying the Ridge with partial progress read after the fight"
    return linked, late
end

function Fixtures.QuestStopScenes(root, mock, addonRoot)
    local recipient = { id = 91900, name = "Sella Marsh" }
    local named = Fixtures.Quest(root, mock, function(ns)
        local records = ns.Journey.Mine().questEpisodes
        local handIn = records[#records]
        assert(handIn.state == "turnedIn")
        handIn.handInNpcID, handIn.handInNpcName = recipient.id, recipient.name
        ns.Journey.Touch()
        ns.UI.RefreshJourneyPage(false)
    end, addonRoot)
    named.label = "A named hand-in and a level-up"
    local pair = Fixtures.Quest(root, mock, function(ns)
        local journey = ns.Journey.Mine()
        local at = journey.levels[11].at
        ns.Quests.TurnIn(journey, 90101, at + 20, "The Watch Reports", 50, 0, recipient)
        ns.Quests.TurnIn(journey, 90102, at + 50, "Supplies for the Watch", 50, 0, recipient)
        ns.UI.RefreshJourneyPage(false)
    end, addonRoot)
    pair.label = "Two hand-ins to one recipient at a recorded stop"
    return named, pair
end

function Fixtures.QuestPassageOutings(root, mock, withRecipient, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    mock.Reset()
    local first = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
    local second, map, questID = first + 86400, 1429, 76
    local title, level = "The Jasperlode Mine", 9
    local objective = { text = "Scout through the Jasperlode Mine", type = "event",
        numFulfilled = 0, numRequired = 1, finished = false }
    local function At(at, landmark)
        mock.now, mock.monotonic, mock.subZone = at, at - first + 3600, landmark
    end

    local originalBuild, originalQuest = GetBuildInfo, GetQuestID
    local ok, result, readings = pcall(Capture, mock, function()
        GetBuildInfo = function() return "1.60.1", "71139", "Nov 25 2026", 16001 end
        GetQuestID = function() return questID end
        At(first, "Goldshire")
        mock.mapID, mock.zone = map, "Elwynn Forest"
        mock.mapNames[map], mock.quests = mock.zone, {}
        mock.SetUnit("player", F.Like(F.SELF, { level = level }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local journey = ns.Journey.Begin(ns.ownGUID, first, level, map)
        local function Stop(from, to, landmark, x)
            return { kind = "stop", from = from, to = to, seconds = to - from, mapID = map,
                subZone = landmark, x = x, y = 0.6, r = 20, levelFrom = level, levelTo = level,
                diaryRecordID = ns.NewJourneyID() }
        end
        journey.segments = { Stop(first, first + 120, "Goldshire", 0.42),
            Stop(first + 240, first + 600, "Jasperlode Mine", 0.62) }
        local function Sitting(from)
            return { from = from, to = from + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        end
        local firstSitting = Sitting(first)
        journey.sittings = ns.Sittings.Lines({ firstSitting })
        ns.Fire("SD_WORLD_SETTLED")
        local function ReadOuting(at)
            ns.Journey.Touch()
            local main = Copy(ns, at, false)
            local expanded = Copy(ns, at, true)
            return { main = main, expanded = expanded }
        end

        At(first + 30, "Goldshire")
        mock.quests = { { questID = questID, title = title, objectives = { objective } } }
        mock.fire("QUEST_ACCEPTED", 1, questID)
        At(first + 300, "Jasperlode Mine")
        objective.numFulfilled, objective.finished = 1, true
        mock.fire("QUEST_LOG_UPDATE")
        mock.RunTimers()
        At(first + 601, "Jasperlode Mine")
        local firstOuting = ReadOuting(first)

        At(second + 30, "Goldshire")
        journey.segments[#journey.segments + 1] = Stop(second, second + 600, "Goldshire", 0.42)
        journey.sittings = ns.Sittings.Lines({ firstSitting, Sitting(second) })
        if withRecipient then
            mock.SetUnit("questnpc", { name = { "Marshal Dughan" }, guid = "Creature-0-0-0-0-240-00000001", isPlayer = false })
        end
        mock.fire("QUEST_COMPLETE")
        mock.fire("QUEST_TURNED_IN", questID, 50, 0)
        At(second + 601, "Goldshire")
        local secondOuting = ReadOuting(second)
        return { label = withRecipient and "Marshal Dughan recorded at the hand-in" or "Hand-in with an unreadable recipient",
            outings = { firstOuting, secondOuting } }
    end)
    GetBuildInfo, GetQuestID = originalBuild, originalQuest
    assert(ok, result)
    result.readings = readings
    return result
end

function Fixtures.QuestDelivery(root, mock, variant, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    mock.Reset()
    local result, readings = Capture(mock, function()
        local start = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
        local ironforge = variant ~= "supplies"
        local map, zone = ironforge and 1455 or 1432, ironforge and "Ironforge" or "Loch Modan"
        local place = ironforge and "The High Seat" or "Thelsamar"
        local quest, title = 92901, ironforge and "The Copper Accord" or "Night Watch Supplies"
        local npc = ironforge and "Warden Redstone" or "Keeper Finch"
        local npcID = 12501
        local item, count = ironforge and "Copper Tablet" or "Watch Lantern", ironforge and 1 or 3
        local quests = { [quest] = title, [92902] = "Heirlooms of the Hall", [92903] = "Rest for the Watch" }
        local dialogID, afterReward
        GetBuildInfo = function() return "1.60.1", "71309" end
        GetQuestID = function() return dialogID end
        GetQuestText = function() return "This errand is for " .. npc .. "." end
        GetObjectiveText = function() return ("Deliver %s to %s."):format(item, npc) end
        GetNumQuestItems = function() return 1 end
        GetQuestItemInfo = function(kind)
            if kind == "required" then return item, nil, count, nil, nil, 12901 end
            return "A Reward", nil, 1, nil, nil, 13901
        end
        GetQuestReward = function() if afterReward then afterReward() end end
        hooksecurefunc = function(name, hook)
            if name == "GetQuestReward" then afterReward = hook end
        end
        C_QuestLog.GetTitleForQuestID = function(id) return quests[id] end
        mock.now, mock.mapID, mock.zone, mock.subZone = start, map, zone, place
        mock.mapNames[map], mock.quests = zone, {}
        mock.SetUnit("player", F.Like(F.SELF, { level = 21 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local j = ns.Journey.Begin(ns.ownGUID, start, 21, map)
        j.segments = {
            { kind = "stop", from = start, to = start + 300, seconds = 300, mapID = map,
                subZone = ironforge and "The Commons" or place, x = 0.4, y = 0.6,
                levelFrom = 21, levelTo = 21, diaryRecordID = ns.NewJourneyID() },
            { kind = "stop", from = start + 310, to = start + 600, seconds = 290, mapID = map,
                subZone = place, x = 0.6, y = 0.4, levelFrom = 21, levelTo = 21,
                diaryRecordID = ns.NewJourneyID() },
        }
        j.sittings = ns.Sittings.Lines({ { from = start, to = start + 600,
            id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
        ns.Fire("SD_WORLD_SETTLED")
        local function Dialog(id, name, creature)
            dialogID = id
            mock.SetUnit("questnpc", { name = { name }, guid = ("Creature-0-0-0-0-%s-00000001"):format(creature),
                isPlayer = false })
        end
        local witnessedMilestone = variant == "witnessedMilestone"
        local witnessed = variant == "witnessed" or variant == "jointWitness" or witnessedMilestone
        local witnessLog, witness = {}, "Player-0-EDC7"
        if witnessed then
            ns.Characters.Observe(witness, { first = "Mira", surname = "Reed" })
            ns.Sessions.New({ startedAt = start, endedAt = start + 600, questTurnIns = witnessLog })
        end
        local function Witness(questID)
            if witnessed then
                witnessLog[#witnessLog + 1] = { t = mock.now, questID = questID, participants = { [witness] = "nearby" } }
            end
        end
        if variant == "ironforge" or variant == "briefOnly" or witnessed then
            mock.subZone = "The Commons"
            for i, name in ipairs({ "Harper Wick", "Tamsin Deepwell" }) do
                mock.now = start + i * 30
                Dialog(92901 + i, name, 12501 + i)
                mock.fire("QUEST_COMPLETE")
                mock.fire("QUEST_TURNED_IN", dialogID, 300, 700)
                Witness(92901 + i)
            end
        end
        local pickup = variant == "pickup" or variant == "otherPickup" or variant == "interruptedPickup"
            or variant == "removedPickup"
        local objectiveItem = variant == "otherPickup" and "Vault Seal" or item
        mock.now, mock.subZone = pickup and start + 210 or start + 330, pickup and "The Commons" or place
        Dialog(quest, npc, npcID)
        mock.fire("QUEST_DETAIL")
        local event = (variant == "completedEvent" or witnessedMilestone) and { text = "The accord is ready to present", type = "event",
            numFulfilled = 0, numRequired = 1, finished = false }
        if pickup then
            event = { text = objectiveItem .. ": 0/1", type = "item", numFulfilled = 0, numRequired = 1, finished = false }
        end
        if variant == "ironforge" or variant == "differentCycle" or event then
            mock.quests = { { questID = quest, title = title, objectives = event and { event } or {} } }
            mock.fire("QUEST_ACCEPTED", 1, quest)
        end
        local function Sighting()
            ns.Journey.Append(j, "worldMoments", { kind = "rare", name = npc, t = mock.now, npcID = npcID,
                direct = true, subZone = place, mapID = map })
        end
        if ironforge and not (pickup or witnessedMilestone) then Sighting() end
        mock.now = pickup and start + 240 or start + 350
        if event then
            event.numFulfilled, event.finished = 1, true
            if pickup then event.text = objectiveItem .. ": 1/1" end
            mock.fire("QUEST_LOG_UPDATE")
            mock.RunTimers()
            mock.now = start + 360
            if witnessedMilestone then
                Sighting()
                mock.now = mock.now + 2
            end
        end
        mock.subZone = place
        if variant == "interruptedPickup" then
            local objective = assert(j.questEpisodes[#j.questEpisodes])
            ns.JournalMemories.SetEncounterNote(ns.ownGUID,
                { ref = ("quest-objectives:%s:%s"):format(quest, objective.cycle), at = objective.t },
                "I checked the seal before leaving.")
        end
        if variant ~= "briefOnly" and not witnessed then mock.fire("QUEST_PROGRESS") end
        if variant == "differentNpc" then Dialog(quest, npc, npcID + 10) end
        if variant == "differentCycle" then
            ns.Quests.BreakContinuity(j)
            mock.fire("QUEST_ACCEPTED", 1, quest)
        end
        if variant == "cancelled" then mock.fire("QUEST_FINISHED") end
        mock.fire("QUEST_COMPLETE")
        if variant ~= "noSubmission" then GetQuestReward(1) end
        if variant ~= "unconfirmed" then
            if variant ~= "noSubmission" then
                mock.fire("QUEST_FINISHED")
                dialogID = nil
                mock.SetUnit("questnpc", nil)
            end
            mock.fire("QUEST_TURNED_IN", quest, 500, 1400)
            Witness(quest)
            if variant == "jointWitness" then
                local handIn = j.questEpisodes[#j.questEpisodes]
                ns.Journey.Append(j, "chapterEvidence", { kind = "partyQuestHandIn", t = mock.now,
                    me = ns.ownGUID, guid = witness, nearby = true, joint = true, peerAt = mock.now,
                    questID = quest, cycle = handIn.cycle, mapID = map })
            end
        end
        mock.now = start + 601
        local trace = dofile(root .. "/Dev/Replay/Decisions.lua").New(ns)
        local main, expanded = Copy(ns, start, false), Copy(ns, start, true, nil, trace)
        local decisions = trace:Finish()
        local handIn = j.questEpisodes and j.questEpisodes[#j.questEpisodes]
        local captured = handIn and handIn.handInItem
        local function RecipientMemory()
            return table.concat(mock.UnitTooltip(("Creature-0-0-0-0-%s-00000001"):format(npcID)), "\n")
        end
        local tooltip = RecipientMemory()
        local settled, regenerated, corrected, correctedDetails
        if variant == "ironforge" or variant == "pickup" or variant == "removedPickup" then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            local page
            settled, page = Copy(ns, start, false)
            if variant == "pickup" then
                local diary = ns.UI.YourDiary
                local proposal = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
                assert(diary.BookRewriteAccept(proposal))
                regenerated = Copy(ns, start, false)
            end
            if variant == "removedPickup" then
                local index = #j.questEpisodes - 1
                local objective = assert(j.questEpisodes[index])
                assert(objective.state == "objectivesMet")
                table.remove(j.questEpisodes, index)
                ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(objective))
                ns.Journey.Touch()
            else
                handIn.handInItem = nil
                ns.Journey.Revise(j, "questEpisodes", handIn)
            end
            local function CopyAfterCorrection(expanded)
                local ok, copy = pcall(Copy, ns, start, expanded)
                if ok then return copy end
                -- Older writers can leave an empty reading after removing the
                -- only deed their settled passage could support.
                if variant == "removedPickup" and tostring(copy):find("the Copy action did not fill its edit box", 1, true) then
                    return ""
                end
                error(copy, 0)
            end
            corrected, correctedDetails = CopyAfterCorrection(false), CopyAfterCorrection(true)
        end
        local brief = ns.Journey.QuestBrief(j, quest)
        return { label = variant, main = main, expanded = expanded, item = captured, brief = brief,
            tooltip = tooltip, correctedTooltip = corrected and RecipientMemory(),
            trace = decisions, handInAt = handIn and handIn.t,
            settled = settled, regenerated = regenerated, corrected = corrected, correctedDetails = correctedDetails }
    end)
    result.readings = readings
    return result
end

function Fixtures.QuestEndings(root, mock, variant, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    mock.Reset()
    local result, readings = Capture(mock, function()
        local at = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
        local map, place = 1432, "Thelsamar"
        mock.now, mock.mapID, mock.zone, mock.subZone = at, map, "Loch Modan", place
        mock.mapNames[map] = mock.zone
        mock.SetUnit("player", F.Like(F.SELF, { level = 21 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local j = ns.Journey.Begin(ns.ownGUID, at, 21, map)
        j.segments = { { kind = "stop", from = at, to = at + 600, seconds = 600, mapID = map,
            subZone = place, x = 0.6, y = 0.4, levelFrom = 21, levelTo = 21, diaryRecordID = ns.NewJourneyID() } }
        j.sittings = ns.Sittings.Lines({ { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
        local quests = { { "The Lost Lantern", "Watch Lantern", "Keeper Finch" },
            { "The Reedmere Ledger", "Field Ledger", "Ranger Mere" },
            { "A Cracked Seal", "Slate Seal", "Lookout Ash" } }
        local function Stage(id, title, time, cycle, state)
            return ns.Journey.Append(j, "questEpisodes", { questID = id, title = title, cycle = cycle, t = at + time,
                state = state, subZone = place })
        end
        local stagePrior
        if variant == "stages" or variant == "chronicleStages" or variant == "unlinkedStages" then
            local title = "The Road Ledger"
            local first = Stage(93301, title, 30, 101, "turnedIn")
            local step = Stage(93302, title, 40, 102, "accepted")
            local ending = Stage(93302, title, 90, 102, "turnedIn")
            ending.acceptedAt, step.acceptedAt = step.t, step.t
            ending.handInNpcID, ending.handInNpcName = 93302, "Keeper Finch"
            if variant == "stages" then
                step.prerequisiteQuestID, step.prerequisiteHandIn = first.questID, first.diaryRecordID
                stagePrior = first
            elseif variant == "chronicleStages" then
                local loaded = C_AddOns.IsAddOnLoaded
                C_AddOns = setmetatable({ IsAddOnLoaded = function(name)
                    return name == "ForeverChronicle" or loaded(name)
                end }, { __index = C_AddOns })
                local arc = { apiVersion = 4, ChapterOf = function(_, id)
                    return title, id - 93300, 2, nil, "road-ledger"
                end }
                LibStub = { GetLibrary = function(_, name) if name == "Chronicle-1.0" then return arc end end }
                ChronicleDB = { version = 1, quests = {
                    [93301] = { id = 93301, title = title }, [93302] = { id = 93302, title = title },
                } }
                ChronicleCharDB = { journal = {
                    { id = 93301, t = first.t }, { id = 93302, t = ending.t },
                }, done = { [93301] = true, [93302] = true } }
                ns.db.settings.useChronicle = true
            end
        else
            for i, q in ipairs(quests) do
                local id, cycle, offset = 93310 + i, 110 + i, 65 + i * 10
                local pickup = Stage(id, q[1], offset, cycle, "objectivesMet")
                ns.Journey.Append(j, "questObjectiveObservations", { questID = id, cycle = cycle, t = pickup.t,
                    from = pickup.t - 2, subZone = place, changes = { { index = 1, kind = "item", key = q[2],
                        from = 0, to = 1, need = 1, done = true, wasDone = false } } })
            end
            for i, q in ipairs(quests) do
                local cycle = variant == "differentAttempt" and i == #quests and 200 or 110 + i
                local ending = Stage(93310 + i, q[1], 120 + i * 10, cycle, "turnedIn")
                ending.handInNpcID, ending.handInNpcName, ending.moneyReward = 93320 + i, q[3], 500
            end
            for i, name in ipairs({ "Roadside Repairs", "Chest at the Gate", "The Empty Satchel", "Plans for the Mill" }) do
                Stage(93330 + i, name, 180 + i * 10, 130 + i, "objectivesMet")
            end
        end
        mock.now = at + 601
        local main, expanded = Copy(ns, at, false), Copy(ns, at, true)
        local settled, corrected
        if stagePrior then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            settled = Copy(ns, at, false)
            assert(j.questEpisodes[1] == stagePrior)
            table.remove(j.questEpisodes, 1)
            ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(stagePrior))
            ns.Journey.Touch()
            corrected = Copy(ns, at, false)
        end
        return { main = main, expanded = expanded, settled = settled, corrected = corrected }
    end)
    result.readings = readings
    return result
end

local function ArchivedChapter(root, mock, addonRoot, chapterName, chapterID, steps, dates, omitted, annotate, prepare)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    mock.Reset()
    local result, readings = Capture(mock, function()
        mock.now = steps[#steps].t + 86400
        mock.SetUnit("player", F.Like(F.SELF, { level = 22 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.useChronicle, ns.db.settings.introSeen = true, true, true
        mock.fire("PLAYER_LOGIN")

        -- The archive supplies the dated hand-ins and level estimates. The
        -- Chronicle library supplies the chapter metadata even in the control.
        local metadata, done, journal = {}, {}, {}
        local chapter = { apiVersion = 4 }
        function chapter:ChapterOf(id)
            for index, step in ipairs(steps) do
                if step.id == id and not step.unindexed then return chapterName, index, #steps, nil, chapterID end
            end
        end
        local isLoaded = C_AddOns.IsAddOnLoaded
        C_AddOns = setmetatable({ IsAddOnLoaded = function(name)
            return name == "ForeverChronicle" or isLoaded(name)
        end }, { __index = C_AddOns })
        LibStub = { GetLibrary = function(_, name) if name == "Chronicle-1.0" then return chapter end end }
        for _, step in ipairs(steps) do
            metadata[step.id] = { id = step.id, title = step.title }
            if step.id ~= omitted then
                done[step.id] = true
                journal[#journal + 1] = step
            end
        end
        ChronicleDB = { version = 1, quests = metadata }
        ChronicleCharDB = { done = done, journal = {} }
        ns.db.chronicleArchive = { [ns.ownGUID] = { version = 1, journal = journal, levelEstimates = dates } }

        if prepare then prepare(ns) end
        local diary = ns.UI.YourDiary
        local history = assert(ns.ChronicleBridge.History(ns.ownGUID))
        if annotate then
            for _, fact in ipairs(history.dated) do
                if fact.questID == annotate.quest then
                    assert(ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = fact.id, at = fact.t }, annotate.note))
                end
            end
        end
        local function Read(at)
            local main = Copy(ns, at, false)
            local expanded, page = Copy(ns, at, true)
            local day, handIns = ns.DayStart(at), {}
            for _, fact in ipairs(history.dated) do
                if fact.kind == "quest" and ns.DayStart(fact.t) == day then handIns[#handIns + 1] = fact end
            end
            local links, detailRows, estimate = {}, {}, nil
            for _, item in ipairs(page.items) do
                if item.outingLink then links[#links + 1] = { label = item.text, action = item.action } end
                if item.expandedDetail and item.text and not item.action then detailRows[#detailRows + 1] = item.text end
                if item.text and item.text:match("^Level ") then estimate = item.text end
            end
            for _, link in ipairs(links) do
                assert(diary.OpenOutingAt(at))
                local open = diary.OpenOutingDestination
                diary.OpenOutingDestination = function(destination, ...)
                    link.target = destination.at
                    return open(destination, ...)
                end
                local ok, opened = pcall(link.action)
                diary.OpenOutingDestination = open
                assert(ok, opened)
                link.opened = opened and page.recap.entries[page.open].day
                link.action = nil
            end
            return { at = at, day = day, estimate = estimate, main = main, expanded = expanded,
                links = links, handIns = handIns, detailRows = detailRows }
        end
        local outings = {}
        for i, date in ipairs(dates) do outings[i] = Read(date.readAt or date.from) end
        return { outings = outings }
    end)
    result.readings = readings
    return result
end

function Fixtures.WestfallChain(root, mock, addonRoot, omitMine)
    local first = os.time({ year = 2026, month = 11, day = 9, hour = 14 })
    -- Keep the two sittings outside the reader's nearby-work chapter window.
    local mine, last = first + 180, first + 4 * 86400
    local steps = {
        { id = 92742, t = first, title = "Testing the Wells", zone = "Westfall" },
        { id = 92744, t = first + 90, title = "Murloc Gills", zone = "Westfall" },
        { id = 92745, t = mine, title = "The State of the Mines", zone = "Westfall" },
        { id = 92747, t = last, title = "Moonbrook Espionage", zone = "Westfall" },
        { id = 92748, t = last + 300, title = "Explosive Consultation", zone = "Stormwind City" },
        { id = 92749, t = last + 900, title = "A Dynamite Plan", zone = "Stormwind City" },
        { id = 92750, t = last + 1200, title = "Detonation at a Distance", zone = "Stormwind City" },
        { id = 92751, t = last + 1500, title = "Detonation at a Distance", zone = "Stormwind City" },
        { id = 92752, t = last + 1800, title = "Explosive Consultation", zone = "Westfall" },
        { id = 92753, t = last + 2400, title = "Destruction in Deadmines", zone = "Westfall" },
    }
    local dates = {
        { from = first, to = mine + 1, low = 11, high = 13 },
        { from = last, to = steps[#steps].t + 1, low = 14, high = 18 },
    }
    local result = ArchivedChapter(root, mock, addonRoot, "Poison in the Soil", "westfall_forever_poisoned_fields",
        steps, dates, omitMine and 92745)
    result.mine = mine
    return result
end

local function ArchiveObjective(ns, mock, j, step, key, finish, removeAt)
    local function Objective(done)
        return { { kind = "object", key = key, have = done and 1 or 0, need = 1, done = done } }
    end
    mock.now = step.t - 70
    ns.Quests.Accept(j, step.id, mock.now, step.title, Objective(false))
    if finish then
        mock.now = step.t - 35
        assert(ns.Quests.Observe(j, step.id, mock.now, step.title, Objective(true)))
    end
    if removeAt then
        mock.now = removeAt
        local cycle = assert(ns.Quests.Remove(j, step.id, mock.now))
        assert(ns.Quests.CloseUnknown(j, step.id, cycle, mock.now + ns.Quests.REMOVAL_WAIT))
    end
end

function Fixtures.ArchiveClosure(root, mock, addonRoot, variant)
    local first = os.time({ year = 2026, month = 11, day = 15, hour = 14 })
    local nextDate = first + 4 * 86400
    local westfall = variant == "forge"
    local place = westfall and "Westfall" or "The Foothills"
    local steps = {
        { id = westfall and 92752 or 100031, t = first, title = westfall and "Explosive Consultation" or "Ask the Watch", zone = place },
        { id = westfall and 92753 or 100032, t = first + 180, title = westfall and "Destruction in Deadmines" or "Set the Signal", zone = place },
        { id = westfall and 92819 or 100033, t = nextDate + 90, title = westfall and "Destruction in Deadmines" or "Light the Signal", zone = place, unindexed = westfall },
    }
    local placing, firing = steps[2], steps[3]
    local firstKey = westfall and "Explosives placed" or "Signal charge placed"
    local secondKey = westfall and "Detonator used" or "Signal lit"
    local dates = {
        { from = first, to = placing.t + 1, low = 14, high = 18 },
        { from = firing.t, to = firing.t + 1, readAt = variant == "open" and firing.t - 70 or nil, low = 18, high = 19 },
    }
    local omitted = variant == "broken" and placing.id or variant == "open" and firing.id
    if variant == "unrelated" then
        steps[3] = { id = 100034, t = firing.t, title = firing.title, zone = place }
    end
    local function Prepare(ns)
        GetBuildInfo = function() return "1.60.1", "71139" end
        if not westfall and ns.QuestPassages.ObjectiveDeeds then
            local deeds = ns.QuestPassages.ObjectiveDeeds
            deeds[placing.id] = { build = 71139, objective = firstKey, kind = "placedBeside",
                object = "the signal charge", landmark = "the watchtower" }
            deeds[firing.id] = { build = 71139, objective = secondKey, kind = "triggered",
                object = "the signal", instrument = "the fuse", predecessor = placing.id }
        end
        local map = westfall and 1436 or 1424
        mock.mapID, mock.zone, mock.subZone = map, place, place
        local j = ns.Journey.Begin(ns.ownGUID, first - 90, 22, map)
        ArchiveObjective(ns, mock, j, placing, firstKey, true, placing.t)
        local at = variant ~= "open" and firing.t or nil
        if variant == "otherTime" then at = firing.t - 10 end
        if variant == "wrongBuild" then GetBuildInfo = function() return "1.60.1", "69893" end end
        ArchiveObjective(ns, mock, j, firing, secondKey, variant ~= "incomplete", at)
        j.sittings = ns.Sittings.Lines({ { from = first, to = placing.t + 1 },
            { from = firing.t - 70, to = firing.t + 1 } })
        mock.now = nextDate + 86400
    end
    return ArchivedChapter(root, mock, addonRoot, westfall and "Poison in the Soil" or "The Watchtower Signal",
        westfall and "westfall_forever_poisoned_fields" or "watchtower-signal", steps, dates, omitted, nil, Prepare)
end
function Fixtures.FerryChapter(root, mock, omitPrevious, note)
    local start = os.time({ year = 2026, month = 11, day = 10, hour = 14 })
    local steps = {
        { id = 100001, t = start, title = "Count the Ferries", zone = "The Foothills" },
        { id = 100002, t = start + 60, title = "Mend the Landing", zone = "The Foothills" },
        { id = 100003, t = start + 120, title = "Reopen the Crossing", zone = "The Foothills" },
    }
    local dates = { { from = start, to = start + 121, low = 10, high = 11 } }
    local result = ArchivedChapter(root, mock, nil, "The Ferry Watch", "ferry-watch", steps, dates,
        omitPrevious and steps[2].id, note and { quest = steps[2].id, note = note })
    return result.outings[1]
end

function Fixtures.QuestAttempt(root, mock, variant, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    local first = os.time({ year = 2026, month = 11, day = 12, hour = 14 })
    -- Keep the sittings outside the reader's same-attempt chapter window.
    local middle, last = first + 16 * 86400, first + 32 * 86400
    local result, readings = Capture(mock, function()
        mock.Reset()
        mock.now, mock.mapID, mock.zone, mock.subZone = first, 1412, "Mulgore", "Red Rocks"
        mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local journey = ns.Journey.Begin(ns.ownGUID, first, 12, 1412)
        local title = "Report from the Old Road"
        local invalidAttempt = variant == "missingCycle" or variant == "noCycle"
        local sawAcceptance = invalidAttempt or variant == "failed"
        local function Record(at, state, cycle, place, hidden)
            local objective = state == "progress" and { kind = "item", from = 1, to = 2, need = 3 } or nil
            local saved = ns.Journey.Append(journey, "questEpisodes", { t = at + 30, state = state, title = title,
                cycle = cycle, questID = 100021, subZone = place, objective = objective,
                acceptedAt = sawAcceptance and first + 10 or nil,
                handInNpcID = state == "turnedIn" and 10101 or nil,
                handInNpcName = state == "turnedIn" and "Keeper Rowan" or nil }, { mapID = 1412, subZone = place })
            journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 150, seconds = 150,
                mapID = 1412, subZone = place, x = 0.5, y = 0.5, r = 20, levelFrom = 12, levelTo = 12 }
            if hidden then saved.custom = { hidden = true } end
            return { from = at, to = at + 150, at = saved.t }
        end
        local function Read(at)
            ns.Journey.Touch()
            local main, page = Copy(ns, at, false)
            local links = {}
            for _, item in ipairs(page.items) do
                if item.outingLink and (item.text == "Read how the quest ended"
                    or item.text == "Read where you finished the objectives" or item.text == "Read the earlier progress"
                    or item.text == "Read the quest’s beginning") then
                    links[#links + 1] = { label = item.text, action = item.action }
                end
            end
            for _, link in ipairs(links) do
                local diary = ns.UI.YourDiary
                assert(diary.OpenOutingAt(at))
                local open = diary.OpenOutingDestination
                diary.OpenOutingDestination = function(destination, ...)
                    link.target = destination.at
                    return open(destination, ...)
                end
                local ok, opened = pcall(link.action)
                diary.OpenOutingDestination = open
                assert(ok, opened)
                link.opened = opened and page.recap.entries[page.open].day
                link.action = nil
            end
            return { main = main, links = links }
        end
        local cycle = variant == "missingCycle" and 0 or 10
        if variant == "noCycle" then cycle = nil end
        if sawAcceptance then
            ns.Journey.Append(journey, "questEpisodes", { t = first + 10, state = "accepted", title = title,
                cycle = cycle, questID = 100021, acceptedAt = first + 10 }, { mapID = 1412, subZone = "Red Rocks" })
        end
        local opening = Record(first, "progress", cycle, "Red Rocks")
        journey.sittings = ns.Sittings.Lines({ opening })
        mock.now = first + 160
        local before = Read(first)
        local ranges = { opening }
        if variant == "milestones" or variant == "differentAttempt" or variant == "hidden" then
            ranges[#ranges + 1] = Record(middle, "objectivesMet", variant == "differentAttempt" and 11 or cycle,
                "Winterhoof Water Well", variant == "hidden")
        elseif variant == "failed" then
            ranges[#ranges + 1] = Record(middle, "failed", cycle, "Winterhoof Water Well")
        end
        local closing = Record(last, "turnedIn", variant == "differentAttempt" and 12 or cycle, "Bloodhoof Village")
        ranges[#ranges + 1] = closing
        journey.sittings = ns.Sittings.Lines(ranges)
        mock.now = last + 160
        return { before = before, opening = Read(first), middle = #ranges == 3 and Read(middle) or nil,
            closing = Read(last), first = opening.at, second = #ranges == 3 and ranges[2].at or nil, last = closing.at }
    end)
    result.readings = readings
    return result
end

function Fixtures.QuestWithAnEnding(root, mock, variant, addonRoot, correction, draft)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    local result, readings = Capture(mock, function()
        mock.Reset()
        local start = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
        local map, title, quest = 1412, "Supplies for the Watch", 91984
        mock.now, mock.mapID, mock.zone, mock.subZone = start, map, "Mulgore", "Red Rocks"
        mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local recap = variant == "manuscriptRecap" or variant == "recapNote"
        local object = variant == "objectEnding"
        local olderEdition = variant == "olderLootEdition"
        local companionLoot = variant == "withLoot" or variant == "annotatedLoot" or olderEdition
        local roadBetween = variant == "roadBetween"
        local flightLater = variant == "flightLater" or variant == "flightAside" or variant == "flightLaterDetour"
        local locatedMilestone = variant == "locatedMilestone" or variant == "notedMilestone" or variant == "studyMilestone"
        local flightDetour = variant == "flightDetour" or variant == "flightLaterDetour"
        local returnsToOrigin = variant == "flightReturnOrigin"
        local flightReturn = variant == "flightReturn" or returnsToOrigin
        local flightApproach = variant == "flightApproach" or flightLater or flightDetour or flightReturn
        local legacyLore, notedLore = variant == "legacyLore", variant == "notedLore"
        local roadLore = legacyLore or variant == "roadLore"
        local roadArrival = roadLore or variant == "road"
        local lore = variant == "bookLore" or variant == "dialogueLore" or variant == "unrelatedLore" or variant == "lateLore"
            or roadLore or notedLore
        local unnamed = variant == "unnamed" or variant == "unknownPlace" or variant == "intervening"
            or locatedMilestone or companionLoot or roadBetween or flightApproach or lore
        local correctedRecipient = variant == "manuscript" or variant == "missingRecipient"
        local namedFight = variant == "namedFight" or variant == "notedFight"
        local anonymousFight = variant == "anonymousFight"
        local closeFight = variant == "closeFight"
        local gift = variant == "interveningGift"
        local twoAttempts = variant == "twoAttempts"
        local resumption = namedFight or anonymousFight or closeFight or gift or twoAttempts
        local manuscript = resumption or correction == "landmark" or correctedRecipient or variant == "manuscriptNote"
            or variant == "differentRecipient" or object or variant == "openManuscript"
        if manuscript or recap then
            ns.QuestPassageData = {
                quests = { [quest] = { build = 69893, title = title } },
                passages = { [quest] = { { id = "quest:watch:completion", variant = "reviewed", promote = true,
                    role = not recap and "questCompletion" or nil,
                    required = not object and variant ~= "manuscriptRecap" and { { fact = "hand_in_npc", value = 91900 } } or nil,
                    prose = recap and "I gathered the blooms for the watch’s lamps at Red Rocks."
                        or object and "I placed the blooms in the watch’s offering bowl."
                        or "I brought Sella Marsh the blooms she needed for the watch’s lamps." } } },
            }
        end
        local j = ns.Journey.Begin(ns.ownGUID, flightApproach and start - 1000 or start, 12, map)
        local function Stop(from, to, landmark, x)
            return { kind = "stop", from = start + from, to = start + to, seconds = to - from,
                mapID = map, subZone = landmark, x = x, y = 0.5, r = 20,
                levelFrom = 12, levelTo = 12, diaryRecordID = ns.NewJourneyID() }
        end
        local first = Stop(flightApproach and 210 or roadArrival and 80 or 0, 360,
            flightLater and "Owl Ridge" or "Red Rocks", 0.5)
        if flightLater then mock.subZone = first.subZone end
        local last = Stop(380, 600, "Bloodhoof Village", 0.57)
        j.segments = { first, last }
        if flightApproach then
            mock.mapNames[1413] = "The Barrens"
            mock.mapNames[1437] = "Wetlands"
            local function Flight(from, to, origin, destination)
                return { kind = "flight", from = start + from, to = start + to, mapID1 = origin, mapID2 = destination,
                    levelFrom = 12, levelTo = 12, diaryRecordID = ns.NewJourneyID() }
            end
            local camp = Stop(-1000, flightLater and -560 or -180, "Old Camp", 0.45)
            camp.mapID = 1413
            local flight = Flight(flightLater and -560 or -180, flightLater and -260 or 120,
                camp.mapID, flightDetour and 1437 or first.mapID)
            local errands = Stop(flightLater and -260 or 120, 200, "The Landing", 0.46)
            errands.mapID, errands.act = flight.mapID2, { questsOut = 2 }
            j.segments = { camp, flight, errands, first, last }
            if flightLater then
                for _, segment in ipairs(j.segments) do segment.x, segment.y = nil, nil end
            end
            if flightReturn then
                camp.mapID, camp.to, camp.seconds = returnsToOrigin and camp.mapID or first.mapID, start - 650, 350
                local outward = Flight(-650, -440, camp.mapID, 1437)
                table.insert(j.segments, 2, outward)
                flight.mapID1 = returnsToOrigin and camp.mapID or outward.mapID2
                if returnsToOrigin then
                    table.insert(j.segments, 3, Flight(-400, -240, outward.mapID2, camp.mapID))
                end
            end
        elseif roadArrival then
            local origin = { t = start + 10, mapID = 1413, place = "The Barrens", x = 0.4, y = 0.41, level = 12 }
            local arrival = { t = first.from, mapID = map, place = first.subZone, x = first.x, y = first.y, level = 12 }
            table.insert(j.segments, 1, { kind = "road", from = origin.t, to = arrival.t, mapID = map,
                pts = { origin.x, origin.y, arrival.x, arrival.y }, levelFrom = 12, levelTo = 12,
                diaryRecordID = ns.NewJourneyID() })
            ns.TravelStories.Add(j, origin, arrival, { mode = "foot", covered = true, continuous = true })
        elseif roadBetween then
            last.mapID, last.subZone = 1413, "The Crossroads"
            mock.mapNames[1413] = "The Barrens"
            local origin = { t = first.to, mapID = map, place = first.subZone, x = first.x, y = first.y, level = 12 }
            local arrival = { t = last.from, mapID = last.mapID, place = last.subZone, x = last.x, y = last.y, level = 12 }
            table.insert(j.segments, 2, { kind = "road", from = origin.t, to = arrival.t, mapID = last.mapID,
                pts = { origin.x, origin.y, arrival.x, arrival.y }, levelFrom = 12, levelTo = 12,
                diaryRecordID = ns.NewJourneyID() })
            ns.TravelStories.Add(j, origin, arrival, { mode = "foot", covered = true, continuous = true })
        end
        j.sittings = ns.Sittings.Lines({ { from = flightApproach and start - 1000 or start, to = start + 600,
            id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })

        local function RecordLore(at)
            local place = variant == "unrelatedLore" and "Winterhoof Water Well" or first.subZone
            local line = place .. " once marked the southern edge of the old cattle road."
            mock.now = start + at
            local where = { mapID = map, zone = mock.zone, subZone = first.subZone }
            if variant == "dialogueLore" then
                return assert(ns.ReadingSources.CaptureDialogue({}, { speaker = "Keeper Rowan", text = line,
                    locale = "enUS", where = where }))
            end
            return assert(ns.ReadingSources.CapturePage({}, { title = "The Drover’s Ledger", page = 1,
                text = "Please close the gate.\n" .. line .. "\nThe steward kept the key.", locale = "enUS", where = where }))
        end

        local companion, sourceID
        if variant ~= "quiet" and not flightApproach then
            local function Party(firstName, surname, guid, from, to, where)
                ns.Characters.Observe(guid, { first = firstName, surname = surname, fullName = true })
                ns.Diary.Add(guid, { source = "test" })
                local session = ns.Sessions.New({ me = ns.ownGUID, source = "group", startedAt = start + from,
                    endedAt = start + to, participants = { [guid] = { since = start + from, last = start + to,
                        seconds = to - from, near = { { start + from, start + to } } } } })
                ns.Interactions.Add(guid, "group_join", { time = start + from, session = session.id, where = where })
                return guid
            end
            companion = Party("Mira", "Reed", "Player-4707-00000708", 3, 598, first)
            if variant ~= "quietCompany" then Party("Bram", "Ash", "Player-4707-00000709", 320, 355, first) end
        end
        if variant ~= "quiet" and variant ~= "quietCompany" then
            if not (roadLore or resumption) then
                local fight = ns.Journey.Append(j, "combatEncounters", { t = start + 260, started = start + 260,
                    ended = start + 270, result = "left", subZone = first.subZone }, first)
                if companion then ns.Interactions.Add(companion, ns.Witnesses.AID, { time = start + 270, where = first,
                    context = { started = start + 260, ended = start + 270, action = "kill", grouped = true,
                        evidence = 1, method = "party_kill", substantial = true, encounter = fight.diaryRecordID,
                        rank = "normal", name = "Prairie Wolf", npcID = 2958 } }) end
            end

            local function Objective(have)
                return { { kind = "item", key = "Ridge Bloom", have = have, need = 3, done = have == 3 } }
            end
            mock.now = start + 310
            ns.Quests.Accept(j, quest, mock.now, title, Objective(2))
            if lore and variant ~= "lateLore" then sourceID = RecordLore(330) end
            mock.now = start + 340
            local step = assert(ns.Quests.Observe(j, quest, mock.now, title, Objective(3)))
            if namedFight or anonymousFight then
                local fight = ns.Journey.Append(j, "combatEncounters", { t = start + 348, started = start + 348,
                    ended = start + 355, result = "left", subZone = first.subZone }, first)
                if namedFight then
                    ns.Interactions.Add(companion, ns.Witnesses.AID, { time = start + 355, where = first,
                        context = { started = start + 348, ended = start + 355, action = "kill", grouped = true,
                            evidence = 1, method = "party_kill", substantial = true, encounter = fight.diaryRecordID,
                            rank = "normal", name = "Prairie Wolf", npcID = 2958 } })
                end
                if variant == "notedFight" then
                    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "field-note:fight",
                        at = start + 353, mapID = map }, "I kept watch by the fence.")
                end
            elseif closeFight then
                ns.Journey.Append(j, "closeCalls", { t = start + 353, pct = 4, seconds = 15,
                    name = "Prairie Wolf", npcID = 2958 }, first)
            elseif gift then
                ns.Interactions.Add(companion, "trade", { time = start + 353, where = first,
                    context = { tradeId = 84, given = {}, received = {
                        { link = "|cff0070dd|Hitem:90015|h[Trail Staff]|h|r", count = 1 },
                    } } })
            elseif twoAttempts then
                local otherQuest, otherTitle = 91985, "A Letter for the Watch"
                ns.Quests.Accept(j, otherQuest, start + 345, otherTitle,
                    { { kind = "item", key = "Sealed Letter", have = 0, need = 1 } })
                ns.Quests.Observe(j, otherQuest, start + 350, otherTitle,
                    { { kind = "item", key = "Sealed Letter", have = 1, need = 1, done = true } })
                mock.now = start + 365
                ns.Quests.TurnIn(j, otherQuest, mock.now, otherTitle, 20, 0, { id = 91901, name = "Alder Moss" })
            end
            if variant == "flightAside" then
                ns.Journey.Append(j, "closeCalls", { t = start + 295, pct = 4, seconds = 15,
                    name = "Prairie Wolf", npcID = 2958 }, first)
            end
            if locatedMilestone then
                ns.Journey.Level(j, 13, start + 370, first)
                last.levelFrom, last.levelTo = 13, 13
                if variant == "notedMilestone" then
                    ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "level-milestone:13",
                        at = start + 370, mapID = map }, "I kept the empty basket.")
                elseif variant == "studyMilestone" then
                    first.to, first.seconds = start + 350, 350
                    local well = { mapID = map, zone = mock.zone, subZone = "Winterhoof Water Well", t = start + 358 }
                    assert(ns.MemorablePlaces.Record(j, well, "loc.215.winterhoof-well", well.t))
                end
            end
            if variant == "lateLore" then sourceID = RecordLore(345) end
            if variant ~= "solo" and variant ~= "road" and not (unnamed or resumption) then
                ns.ChapterEvidence.Append(j, { kind = "partyQuest", state = "held", guid = "Player-4707-00000709", nearby = true,
                    me = ns.ownGUID, t = step.t, questID = quest, cycle = step.cycle, title = title }, first)
            end
            if variant == "note" or variant == "manuscriptNote" or variant == "recapNote" or notedLore then
                ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "quest-objectives:" .. quest .. ":" .. step.cycle,
                    at = step.t, mapID = map }, "I kept the empty basket.")
            end
            if companionLoot then
                local opening
                for i = 1, 3 do
                    local record = ns.Journey.Append(j, "companionGathering", { t = start + 350 + i, guid = companion,
                        skill = "mining", itemID = 2771, name = "Tin Ore", count = olderEdition and 8 or 2,
                        subZone = first.subZone }, first)
                    opening = opening or record
                end
                if variant == "annotatedLoot" then
                    ns.JournalMemories.SetEncounterNote(ns.ownGUID,
                        { ref = "companion-gathering:" .. opening.diaryRecordID, at = start + 353 }, "I marked the vein.")
                end
            end
            if variant ~= "open" and variant ~= "openManuscript" then
                mock.now, mock.subZone = start + 430, variant == "unknownPlace" and mock.zone or last.subZone
                if roadBetween then mock.mapID, mock.zone = last.mapID, "The Barrens" end
                if variant == "intervening" then j.levels[13] = { at = start + 400 } end
                local npc = variant == "differentRecipient" and { id = 91901, name = "Alder Moss" }
                    or { id = 91900, name = "Sella Marsh" }
                ns.Quests.TurnIn(j, quest, mock.now, title, 50, 0, not (object or unnamed) and npc or nil)
                ns.Quests.RecordItemReward(j, { questID = quest, link = "|Hitem:91986|h[Watchkeeper Boots]|h" }, mock.now, mock.now)
            end
        end
        mock.now = start + 500
        local contribution = ns.Campfire.RecordSiteMoment(j, "contributed", 1307229, "Camp Chair", last)
        if variant == "campNote" or correction then
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "campsite:" .. contribution.diaryRecordID,
                at = mock.now, mapID = map }, "I mended a strap here.")
        end
        mock.now = start + 601
        ns.Journey.Touch()
        local main = Copy(ns, start, false)
        local expanded = variant ~= "quiet" and Copy(ns, start, true) or nil
        local settled, blocks, corrected, removedLore, clearedCopy, settledDetails
        if variant == "bookLore" or roadLore or flightLater or locatedMilestone then
            mock.now = mock.now + ns.Sittings.GAP + 120
            local claims = ns.PublishedBook.Claims
            if legacyLore then ns.PublishedBook.Claims = function() end end
            ns.UI.YourDiary.BookText.Settle(mock.now)
            ns.PublishedBook.Claims = claims
            local _, box
            settled, _, box = Copy(ns, start, false)
            if variant == "bookLore" then
                assert(ns.ReadingSources.DeleteSource(ns.ownGUID, sourceID))
                clearedCopy = box.text == ""
                removedLore = Copy(ns, start, false)
            end
        end
        if olderEdition then
            local narrative = ns.UI.JourneyText.Narrative
            local compose = narrative.Compose
            narrative.Compose = function(beats, ...)
                for _, beat in ipairs(beats) do beat.routineLoot = nil end
                return compose(beats, ...)
            end
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            narrative.Compose = compose
            ns.Journey.Touch()
            settled, corrected = Copy(ns, start, false), Copy(ns, start, true)
        elseif variant == "guest" or correctedRecipient or recap or resumption then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            settled, blocks = Copy(ns, start, false), {}
            local editions = assert(ns.PublishedBook.Editions(ns.ownGUID), "the closed quest outing did not settle")
            for _, edition in pairs(editions) do
                for _, part in ipairs(edition.parts) do
                    for _, block in ipairs(part.blocks) do blocks[#blocks + 1] = block end
                end
            end
            if resumption then settledDetails = Copy(ns, start, true) end
            if correctedRecipient then
                local handIn = j.questEpisodes[#j.questEpisodes]
                if variant == "missingRecipient" then
                    handIn.handInNpcID, handIn.handInNpcName = nil, nil
                else
                    handIn.handInNpcID, handIn.handInNpcName = 91901, "Alder Moss"
                end
                ns.Journey.Revise(j, "questEpisodes", handIn)
                corrected = Copy(ns, start, false)
            end
        end
        local correctedDetails, reopened, reopenedDetails, settledBlocks, repairedBlocks
        if correction then
            local function SavedBlocks()
                local parts = {}
                for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID) or {}) do
                    for _, part in ipairs(edition.parts) do
                        for _, block in ipairs(part.blocks) do parts[block.text] = block.key .. ":" .. block.at end
                    end
                end
                return parts
            end
            if not draft then
                mock.now = mock.now + ns.Sittings.GAP + 120
                ns.UI.YourDiary.BookText.Settle(mock.now)
                settled, settledDetails = Copy(ns, start, false), Copy(ns, start, true)
                settledBlocks = SavedBlocks()
                assert(next(settledBlocks), "the outing settled before correction")
            end
            local handIn = j.questEpisodes[#j.questEpisodes]
            if correction == "deleted" then
                local ref = ns.History.Ref(handIn)
                table.remove(j.questEpisodes)
                ns.History.EraseRevision(ns.ownGUID, ref)
                ns.Journey.Touch()
            else
                if correction == "landmark" then handIn.subZone = nil
                else handIn.handInNpcID, handIn.handInNpcName = nil, nil end
                ns.Journey.Revise(j, "questEpisodes", handIn)
            end
            corrected, correctedDetails = Copy(ns, start, false), Copy(ns, start, true)
            repairedBlocks = SavedBlocks()
            ns.UI.JournalFrame():Hide()
            reopened, reopenedDetails = Copy(ns, start, false), Copy(ns, start, true)
        end
        return { label = "The watch's supplies (" .. variant .. ")", main = main, expanded = expanded,
            settledDetails = settledDetails, correctedDetails = correctedDetails, reopened = reopened,
            reopenedDetails = reopenedDetails, settledBlocks = settledBlocks, repairedBlocks = repairedBlocks,
            settled = settled, blocks = blocks, corrected = corrected, removedLore = removedLore, clearedCopy = clearedCopy }
    end)
    result.readings = readings
    return result
end

function Fixtures.TravelSequence(root, mock, variant, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    local result, readings = Capture(mock, function()
        mock.Reset()
        local start = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
        local nextDay = start + 24 * 60 * 60
        mock.now, mock.mapID, mock.zone = start, 1412, "Mulgore"
        mock.mapNames[1434], mock.mapNames[1437] = "Stranglethorn Vale", "Wetlands"
        mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local j = ns.Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
        local function Leg(kind, from, to, origin, destination)
            return { kind = kind, from = start + from, to = start + to, mapID1 = origin, mapID2 = destination,
                x1 = 0.5, y1 = 0.5, x2 = 0.5, y2 = 0.5, diaryRecordID = ns.NewJourneyID() }
        end
        local mira, alder = "Player-4707-00000708", "Player-4707-00000709"
        ns.Characters.Observe(mira, { first = "Mira", surname = "Reed", fullName = true })
        ns.Characters.Observe(alder, { first = "Alder", surname = "Moss", fullName = true })
        local function Follow(at, guid)
            ns.SharedTravel.Save(j, "follow", at, { [guid] = { firstAt = at - 9, lastAt = at } })
        end
        local fly = variant == "flight"
        local origin = variant == "differentPort" and 1413 or 1434
        j.segments = { Leg("flight", 0, 40, 1412, 1413), Leg(fly and "flight" or "boat", 80, 120, origin, 1437) }
        if variant == "leftPort" then
            table.insert(j.segments, 2, { kind = "stop", from = start + 67, to = start + 72, seconds = 5,
                mapID = 1413, x = 0.5, y = 0.5, diaryRecordID = ns.NewJourneyID() })
        elseif variant == "ferryCompany" then
            assert(ns.Diary.Add(alder, { quiet = true }))
            ns.SharedTravel.Save(j, "boat", start + 120, { [alder] = { firstAt = start + 90, lastAt = start + 110 } })
        end
        local hearth = ns.Journey.Append(j, "travelMilestones", { t = start + 65, kind = "return", name = "Booty Bay",
            spellID = 8690 }, { mapID = 1434 })
        local function Discovery(at, name, xp)
            mock.now = at
            _G.ERR_ZONE_EXPLORED = "Discovered: %s"
            _G.ERR_ZONE_EXPLORED_XP = "Discovered %s: %d experience gained"
            if xp then
                mock.subZone = "The Approach"
                mock.fire("UI_INFO_MESSAGE", 408, "Discovered " .. name .. ": 55 experience gained")
                mock.subZone = name
                mock.fire("CHAT_MSG_COMBAT_XP_GAIN", "Discovered " .. name .. ": 55 experience gained")
            else
                mock.subZone = name
                mock.fire("CHAT_MSG_SYSTEM", "Discovered: " .. name)
            end
            _G.ERR_ZONE_EXPLORED, _G.ERR_ZONE_EXPLORED_XP = nil, nil
        end
        if variant == "errand" or variant == "interruptedErrand" or variant == "notedErrand" then
            local quest, title = 90170, "Lanterns for the Harbour"
            j.segments[1].from = start + 10
            mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Red Rocks"
            mock.now = start + 1
            ns.Quests.Accept(j, quest, mock.now, title)
            ns.Journey.Append(j, "questEpisodes", { questID = quest, cycle = j.openQuests[quest].id,
                t = start + 3, title = title, state = "objectivesMet", subZone = "Red Rocks" })
            if variant == "interruptedErrand" then
                table.insert(j.segments, { kind = "stop", from = start + 125, to = start + 130, seconds = 5,
                    mapID = 1413, x = 0.5, y = 0.5, diaryRecordID = ns.NewJourneyID() })
            end
            mock.now, mock.mapID, mock.zone, mock.subZone = start + 132, 1437, "Wetlands", "Menethil Harbor"
            ns.Quests.TurnIn(j, quest, mock.now, title, 0, 0, { id = 91900, name = "Alder Moss" })
        elseif variant == "exploring" or variant == "localExploring" then
            if variant == "localExploring" then
                j.segments = { { kind = "stop", from = start + 5, to = start + 128, seconds = 123,
                    mapID = 1412, subZone = "Red Rocks", x = 0.5, y = 0.5, diaryRecordID = ns.NewJourneyID() } }
                j.travelMilestones = {}
                mock.mapNames[1412] = "Mulgore"
            end
            mock.mapID, mock.zone = variant == "localExploring" and 1412 or 1437,
                variant == "localExploring" and "Mulgore" or "Wetlands"
            Discovery(start + 128, variant == "localExploring" and "Red Rocks" or "Menethil Harbor", true)
            Discovery(start + 237, variant == "localExploring" and "Stonebrook Ford" or "Dun Modr")
        end
        if variant ~= "localExploring" then
            Follow(start + (variant == "exploring" and 250 or 140), mira)
            Follow(start + (variant == "exploring" and 300 or 190), variant == "differentCompanion" and alder or mira)
        end
        if variant == "many" then
            for offset = 200, 245, 15 do Follow(start + offset, mira) end
        elseif variant == "sparse" then
            j.sharedTravel[2].seenFrom, j.sharedTravel[2].seenTo = nil, nil
        elseif variant == "notes" then
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "travel-milestones:" .. hearth.diaryRecordID, at = hearth.t },
                "I stopped to fix my boot.")
        end
        if variant == "notes" or variant == "notedErrand" then
            local follow = j.sharedTravel[1]
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "shared_travel:" .. follow.diaryRecordID, at = follow.t },
                "I checked the road ahead.")
        end
        if variant == "nextExploring" then
            mock.mapID, mock.zone = 1437, "Wetlands"
            Discovery(nextDay + 8, "Dun Modr")
        end
        Follow(nextDay + 20, mira)
        j.sittings = ns.Sittings.Lines({ { from = start, to = start + 350 }, { from = nextDay, to = nextDay + 30 } })
        mock.now = nextDay + 31
        ns.Journey.Touch()
        local main = Copy(ns, start, false)
        local expanded = Copy(ns, start, true)
        local later = Copy(ns, nextDay, false)
        local result = { main = main, expanded = expanded, later = later }
        if variant == "nextExploring" then result.laterExpanded = Copy(ns, nextDay, true) end
        if variant == "settled" or variant == "exploring" then
            mock.now = mock.now + ns.Sittings.GAP + 120
            local diary = ns.UI.YourDiary
            diary.BookText.Settle(mock.now)
            result.settled = Copy(ns, start, false)
            local _, page = Copy(ns, start, false)
            local proposal = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
            assert(diary.BookRewriteAccept(proposal))
            result.rewritten = Copy(ns, start, false)
            result.rewrittenDetails = Copy(ns, start, true)
            local list, index = j.sharedTravel, 2
            if variant == "exploring" then list, index = j.travelMilestones, 3 end
            local removed = table.remove(list, index)
            if removed then
                ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(removed))
                ns.Journey.Touch()
                result.repaired = Copy(ns, start, false)
                result.repairedDetails = Copy(ns, start, true)
            end
        end
        return result
    end)
    result.readings = readings
    return result
end

function Fixtures.ActivityScene(root, mock, activity, variant, addonRoot)
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local F = dofile(root .. "/tests/fixtures.lua")
    local result, readings = Capture(mock, function()
        mock.Reset()
        local start = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
        mock.now, mock.mapID, mock.zone, mock.subZone = start, 1412, "Mulgore", "Red Rocks"
        mock.mapNames[1434] = "Stranglethorn Vale"
        mock.mapNames[1437] = "Wetlands"
        if activity == "craftPair" and variant == "cooking" then
            mock.mapID, mock.zone, mock.subZone = 1437, "Wetlands", "Deepwater Tavern"
        elseif activity == "craftPair" and variant == "alchemy" then
            mock.mapID, mock.zone, mock.subZone = 1434, "Stranglethorn Vale", "Booty Bay"
        end
        mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
        local ns = mock.LoadAddon(addonRoot or root)
        mock.fire("ADDON_LOADED", ns.addonName)
        ns.db.settings.keepRoute, ns.db.settings.introSeen = true, true
        mock.fire("PLAYER_LOGIN")
        local j = ns.Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
        if activity == "gathering" and variant == "bookLore" then mock.subZone = "Stonebrook Ford" end
        local where = { mapID = mock.mapID, subZone = mock.subZone }
        local separated = variant == "separate"
        local unsavedPassenger = "Player-4707-00000707"
        local correctTrade = activity == "wearTrade" and (variant == "correctedReceipt" or variant == "correctedQuantity" or variant == "correctedWear")
        local function Stop(from, to)
            return { kind = "stop", from = start + from, to = start + to, seconds = to - from,
                mapID = where.mapID, subZone = where.subZone, x = 0.5, y = 0.5, r = 20,
                levelFrom = 12, levelTo = 12, diaryRecordID = ns.NewJourneyID() }
        end
        if activity == "travel" then
            j.segments = {
                { kind = "flight", from = start, to = start + 50, mapID1 = 1412, mapID2 = 1413,
                    x1 = 0.5, y1 = 0.5, x2 = 0.5, y2 = 0.5, diaryRecordID = ns.NewJourneyID() },
                { kind = variant == "flightConnection" and "flight" or "boat", from = start + 70, to = start + 120,
                    mapID1 = separated and 1437 or 1413, mapID2 = 1434,
                    x1 = 0.5, y1 = 0.5, x2 = 0.5, y2 = 0.5, diaryRecordID = ns.NewJourneyID() },
            }
            if variant == "ferryCompany" or variant == "ferryMixed" or variant == "ferryStrangers" then
                local traveller = "Player-4707-00000708"
                ns.Characters.Observe(traveller, { first = "Mira", surname = "Reed", fullName = true })
                if variant ~= "ferryStrangers" then assert(ns.Diary.Add(traveller, { quiet = true })) end
                local passengers = { [traveller] = { firstAt = start + 94, lastAt = start + 105 } }
                if variant ~= "ferryCompany" then
                    ns.Characters.Observe(unsavedPassenger, { first = "Alder", surname = "Moss", fullName = true })
                    passengers[unsavedPassenger] = { firstAt = start + 76, lastAt = start + 89 }
                end
                ns.SharedTravel.Save(j, "boat", start + 120, passengers)
            end
        else
            j.segments = separated and { Stop(0, 60), Stop(70, 145) } or { Stop(0, 145) }
            if activity == "quietRoad" then
                local origin = { t = start + 55, mapID = 1412, place = "Red Rocks", x = 0.5, y = 0.5, level = 12 }
                local arrival = { t = start + 115, mapID = 1412, place = "Stonebrook Ford", x = 0.59, y = 0.5, level = 12 }
                if variant == "same" then arrival.place = origin.place end
                j.segments = { Stop(0, 55), { kind = "road", from = origin.t, to = arrival.t, mapID = 1412,
                    pts = { origin.x, origin.y, arrival.x, arrival.y }, levelFrom = 12, levelTo = 12,
                    diaryRecordID = ns.NewJourneyID() } }
                local covered = variant ~= "gap" and variant ~= "legacyGap"
                local firstArrival = variant ~= "commute" and variant ~= "legacyGap"
                local foes = variant ~= "commute" and variant ~= "laterRoad" and { count = 2 } or nil
                ns.TravelStories.Add(j, origin, arrival, { mode = "foot", covered = covered, continuous = covered,
                    firstArrival = firstArrival, foes = foes })
                if variant == "busy" then ns.Rares.Add(j, "Ashfang", 97801, "rare", start + 35, where) end
                if variant == "laterRoad" then
                    local endPoint = { t = start + 145, mapID = 1412, place = "West Gate", level = 12 }
                    ns.TravelStories.Add(j, arrival, endPoint, { mode = "foot", covered = true, foes = { count = 3 } })
                end
            elseif activity == "dungeonReturn" then
                local function Visit(at, outcome)
                    local defeated = outcome == "success"
                    ns.Instances.New({ name = "The Hall of Thanes", instanceID = 3065, instanceType = "party", difficultyID = 1,
                        startedAt = at, endedAt = at + 65, spans = { { from = at, to = at + 65 } },
                        bossesKilled = defeated and { "Faldrim Anvilmar" } or {},
                        pulls = { { id = 3493, name = "Faldrim Anvilmar",
                            start = at + 10, stop = at + 60, outcome = outcome, killed = defeated or nil,
                            confirmedAt = defeated and at + 60 or nil, startObserved = defeated or nil,
                            confirmation = defeated and "ENCOUNTER_END" or nil } } })
                end
                Visit(start - ns.DAY, "unknown")
                Visit(start + 35, "success")
            elseif activity == "questAndLoot" then
                local companions = variant == "busy" and { "Mira", "Alder", "Bram", "Sella", "Kora", "Vela", "Una", "Nera", "Tala" }
                    or { "Mira" }
                local loot
                for index, name in ipairs(companions) do
                    local guid = ("Player-4707-%08X"):format(1800 + index)
                    ns.Characters.Observe(guid, { first = name, surname = "Reed", fullName = true })
                    for i = 1, 3 do
                        local record = ns.Journey.Append(j, "companionGathering", { t = start + index * 6 + i, guid = guid,
                            skill = "mining", itemID = 2771, name = "Tin Ore", count = index <= 6 and 8 or 2,
                            subZone = where.subZone }, where)
                        loot = loot or record
                    end
                end
                if variant == "lootNote" then
                    ns.JournalMemories.SetEncounterNote(ns.ownGUID,
                        { ref = "companion-gathering:" .. loot.diaryRecordID, at = start + 9 }, "I kept a piece as a sample.")
                end
                local state = (variant == "handIn" or variant == "mixed") and "turnedIn"
                    or variant == "accepted" and "accepted" or "progress"
                if variant ~= "lootOnly" then
                    local progress = state == "progress" and variant ~= "unverified"
                        and { kind = "item", from = 1, to = 2, need = 4 } or nil
                    ns.Journey.Append(j, "questEpisodes", { t = start + 70, questID = 100010, cycle = 1, state = state,
                        title = "Supplies for the Crossing", objective = progress, subZone = where.subZone }, where)
                end
                if variant == "mixed" then
                    ns.Journey.Append(j, "questEpisodes", { t = start + 75, questID = 100011, cycle = 2,
                        state = "progress", title = "Read the Road Signs", subZone = where.subZone,
                        objective = { kind = "object", from = 1, to = 2, need = 4 } }, where)
                end
            elseif activity == "gathering" then
                if variant == "bookLore" then
                    mock.now = start + 30
                    assert(ns.ReadingSources.CapturePage({}, { title = "The Ferryman’s List", page = 1,
                        text = "Stonebrook Ford served as a crossing for mill carts.", locale = "enUS", where = where }))
                end
                for i, subject in ipairs({ "Peacebloom", "Silverleaf" }) do
                    local at = start + i * 40
                    local harvest = ns.Journey.Append(j, "gathering", { t = at, gatheredAt = at, skill = "herbalism",
                        outcome = "gathered", site = subject, subject = subject, subZone = where.subZone }, where)
                    if variant == "gatheringFight" and i == 2 then
                        local fight = ns.Journey.Append(j, "combatEncounters", { t = at - 5, started = at - 5, ended = at + 5,
                            result = "left", subZone = where.subZone }, where)
                        harvest.harvestFight = fight.diaryRecordID
                    end
                end
            elseif activity == "miningReturn" then
                ns.Journey.Append(j, "gathering", { t = start + 40, last = start + 40, gatheredAt = start + 80,
                    skill = "mining", outcome = "gathered", site = 1, subject = "Copper Vein", subZone = where.subZone,
                    recovery = { started = start + 20, t = start + 30, sameVein = true, returned = true, retreat = true },
                    yield = { { itemID = 2770, name = "Copper Ore", count = 1 } } }, where)
            elseif activity == "fish" then
                for i = 1, 2 do
                    ns.Journey.Append(j, "workmanship", { t = start + i * 40, kind = "fish", first = i == 1 or nil,
                        name = "Raw Longjaw Mud Snapper", itemID = 6289, quantity = 1, quality = 1,
                        subZone = where.subZone }, where)
                end
            elseif activity == "craft" then
                ns.Journey.Append(j, "workmanship", { t = start + 20, kind = "learn", recipeID = 3275,
                    recipeName = "Linen Bandage", subZone = where.subZone }, where)
                ns.Journey.Append(j, "workmanship", { t = start + 80, kind = "craft", recipeID = 3275,
                    name = "Linen Bandage", itemID = 1251, quantity = 3, first = true, subZone = where.subZone }, where)
            elseif activity == "craftPair" then
                local tailoring = variant == "tailoring"
                local products = tailoring and { { 2963, 2996, "Bolt of Linen Cloth", 3 }, { 3755, 4238, "Linen Bag", 2 } }
                    or { { 3275, 1251, "Linen Bandage", variant == "largeBatch" and 11 or 3 }, { 3276, 2581, "Heavy Linen Bandage", 2 } }
                local skill = tailoring and 197 or 129
                if variant == "cooking" then
                    products, skill = { { 3373, 3664, "Crocolisk Gumbo", 1 }, { 6500, 5527, "Goblin Deviled Clams", 4 } }, 185
                elseif variant == "alchemy" then
                    products, skill = { { 7837, 6371, "Fire Oil", 2 }, { 1250789, 250340, "Lesser Mageblood Elixir", 3 } }, 171
                end
                local rapid = variant == "cooking" or variant == "alchemy"
                for i, craft in ipairs(products) do
                    local repeatCraft = variant == "alchemy" or variant == "note" or variant == "interleaved"
                        or ((variant == "cooking" or variant == "differentProfession") and i == 2)
                    ns.Journey.Append(j, "workmanship", { t = start + (rapid and 40 + (i - 1) * 4 or i * 40),
                        kind = "craft", skillLine = variant == "differentProfession" and i == 2 and 197 or skill,
                        explicitBatch = repeatCraft or nil, crafts = repeatCraft and craft[4] or nil,
                        endedAt = variant == "lateBatch" and i == 2 and start + 149 or nil,
                        recipeID = craft[1], itemID = craft[2], name = craft[3], quantity = craft[4],
                        first = not repeatCraft or nil, subZone = where.subZone }, where)
                end
            elseif activity == "hearth" then
                local bind = ns.Journey.Append(j, "travelMilestones", { t = start + 40, kind = "bind",
                    name = "Pinehall Inn" }, where)
                ns.Journey.Append(j, "travelMilestones", { t = start + 80, kind = "return", name = "Pinehall Inn",
                    bindID = variant == "unlinked" and ns.NewJourneyID() or bind.diaryRecordID, spellID = 8690 }, where)
            elseif activity == "firstFind" then
                ns.Firsts.Held(j, {})
                ns.Firsts.Found(j, "bag", { t = start + 40, level = 12, from = "loot",
                    link = "|Hitem:2502|h[Woven Pouch]|h", lootReceipt = variant ~= "window" }, where)
            elseif activity == "wearTrade" then
                local trader = "Player-4707-00000708"
                local item, guid = "|Hitem:2501|h[Given Blade]|h", "Item-1-0-83"
                ns.Characters.Observe(trader, { first = "Mira", surname = "Reed", fullName = true })
                if correctTrade then ns.Diary.Add(trader, { quiet = true }) end
                local receivedAt = start + 20 - (variant == "earlier" and ns.DAY or 0)
                ns.Interactions.Add(trader, "trade", { time = receivedAt, where = where,
                    context = { tradeId = 83, given = {}, moneyGiven = variant == "exchange" and 125 or nil,
                        received = { { name = "Given Blade", link = item, count = 1, slot = 1,
                            itemGUID = variant == "contradiction" and "Item-1-0-84" or guid } } } })
                ns.Journey.Append(j, "upgrades", { t = start + 80, level = 12, quality = 2, key = ns.Upgrades.Key(item),
                    link = item, itemGUID = variant ~= "unidentifiedWear" and guid or nil,
                    from = "trade", guid = trader, tradeId = 83 }, where)
            elseif activity == "trade" then
                local trader = "Player-4707-00000708"
                local anonymous = variant == "anonymous"
                if not anonymous then
                    ns.Characters.Observe(trader, { first = "Mira", surname = "Reed", fullName = true })
                end
                local given = anonymous and { link = "|cff0070dd|Hitem:90016|h[Starfire Wand]|h|r", count = 1 }
                    or { link = "|Hitem:3576|h[Tin Bar]|h", count = 2 }
                local received = not anonymous and { { link = "|cff0070dd|Hitem:90015|h[Trail Staff]|h|r", count = 1 } }
                ns.Interactions.Add(trader, "trade", { time = start + 40, where = where,
                    context = { tradeId = 84, given = { given }, received = received or nil } })
            elseif activity == "profession" then
                local name, line = "First Aid", 129
                if variant ~= "independent" then
                    ns.ProfessionCaps.Add(j, { t = start + 20, skillLine = line, name = name, rank = 150 }, where)
                end
                ns.ProfessionCaps.RecordLimit(j, line, { name = name, rank = 150, max = 150 },
                    { name = name, rank = 150, max = 225 }, start + 80)
            elseif activity == "rare" then
                local recordedPlace = where
                if variant == "unknownPlace" then recordedPlace = {}
                elseif variant == "zoneOnly" then recordedPlace = { mapID = where.mapID } end
                ns.Rares.Add(j, "Ashfang", 97801, "rare", start + 80, recordedPlace)
            elseif activity == "campsite" then
                mock.now = start + 40
                ns.Campfire.RecordSiteMoment(j, "built", 1307227, "Basic Campfire", where)
                mock.now = start + 80
                ns.Campfire.RecordSiteMoment(j, "contributed", 1307229, "Camp Chair", where)
            elseif activity == "observedGesture" then
                local mira = F.Like(F.STRANGER, { name = { "Mira", "Reed" } })
                local alder = F.Like(F.FRIEND, { name = { "Alder", "Moss" } })
                mock.SetUnit("nameplate1", mira)
                mock.SetUnit("nameplate2", alder)
                local function Gesture(guid, words, actor, target, event)
                    mock.now = mock.now + 5
                    mock.fire(event or "CHAT_MSG_TEXT_EMOTE", words, actor or "", "", "", target or "", "",
                        0, 0, "", 0, mock.now - start, guid)
                end
                if variant == "localised" then
                    local english = GetLocale
                    _G.GetLocale = function() return "frFR" end
                    Gesture(mira.guid, "Mira Reed fait une révérence.", nil, "Alder Moss")
                    _G.GetLocale = english
                elseif variant == "contrast" then
                    Gesture(mira.guid, "Mira laughs.", "Mira Reed", "Mira Reed")
                    Gesture(mira.guid, "Mira Reed thanks everyone around them.")
                    Gesture(mira.guid, "Mira Reed waves at you.", nil, mock.secret("Ulverston Nye"))
                    Gesture(alder.guid, "Alder Moss bows before Mira Reed.", nil, nil, "CHAT_MSG_EMOTE")
                elseif variant == "unlinked" then
                    ns.Characters.Observe(alder.guid, { first = "Alder", surname = "Moss" })
                    mock.SetUnit("nameplate2", F.Like(F.PUG, { name = { "Alder", "Rowan" } }))
                    Gesture(mira.guid, "Mira Reed waves at Alder Moss.", nil, "Alder")
                    Gesture(mira.guid, "Mira Reed motions for Alder Moss to follow.", "Mira Reed")
                    Gesture(mira.guid, "Mira Reed laughs.")
                    ns.Characters.Observe(F.GARRICK.guid, { first = "Cheers" })
                    Gesture(mira.guid, "Mira Reed cheers!")
                else
                    Gesture(mira.guid, "Mira Reed waves at Alder Moss.")
                    Gesture(ns.ownGUID, "You point at Alder Moss.", nil, "Alder Moss")
                    Gesture(alder.guid, "Alder Moss flexes. Oooooh so strong!", "Alder Moss")
                end
            elseif activity == "gesture" then
                local person = F.Like(F.STRANGER, { name = { "Mira", "Reed" } })
                local other = "Player-4707-00000709"
                ns.Characters.Observe(person.guid, { first = "Mira", surname = "Reed" })
                assert(ns.Diary.Add(person.guid, { quiet = true }))
                mock.position = { x = 0.5, y = 0.5 }
                mock.now = start + 40
                if variant == "gift" then
                    ns.Interactions.Add(person.guid, "trade", { where = ns.Where(),
                        context = { tradeId = 84, given = { { link = "|cff0070dd|Hitem:90016|h[Starfire Wand]|h|r", count = 1 } } } })
                elseif variant == "unrelated" then
                    ns.Characters.Observe(other, { first = "Alder", surname = "Moss" })
                    ns.SmallFavors.Save(j, other, 5697, "Unending Breath", ns.Where())
                elseif variant ~= "alone" then
                    ns.SmallFavors.Save(j, person.guid, 5697, "Unending Breath", ns.Where())
                end
                mock.now = start + 70
                if variant == "bow" then
                    mock.SetUnit("target", person)
                    mock.fire("CHAT_MSG_TEXT_EMOTE", "Mira Reed bows before you.", "", "", "", "", "", 0, 0, "", 0, 71, person.guid)
                    mock.now = mock.now + 1
                    mock.fire("CHAT_MSG_TEXT_EMOTE", "You bow before Mira Reed.", "", "", "", "", "", 0, 0, "", 0, 72, ns.ownGUID)
                else
                    mock.fire("CHAT_MSG_TEXT_EMOTE", "Mira Reed thanks you.", "", "", "", "", "", 0, 0, "", 0, 71, person.guid)
                end
            elseif activity == "favor" then
                local people = {
                    { guid = "Player-4707-00000708", first = "Mira", surname = "Reed" },
                    { guid = "Player-4707-00000709", first = "Alder", surname = "Moss" },
                }
                for i, person in ipairs(people) do
                    ns.Characters.Observe(person.guid, person)
                    mock.now = start + i * 40
                    ns.SmallFavors.Save(j, person.guid, 5697, "Unending Breath", where)
                end
            elseif variant == "routine" then
                j.segments[1].act = { combat = 45 }
            else
                local companion = F.Player{ guid = "Player-4707-00000708", "Mira", "Reed", fullName = true }
                ns.Characters.Observe(companion.guid, { first = "Mira", surname = "Reed" })
                if variant == "settled" then ns.Diary.Add(companion.guid, { quiet = true }) end
                for i, action in ipairs({ "heal", "absorb" }) do
                    local at = start + i * 40
                    ns.Journey.Append(j, "combatEncounters", { t = at - 5, started = at - 5, ended = at + 5,
                        result = "left", subZone = where.subZone,
                        aids = { { at = at, recipient = companion.guid, action = action, substantial = true } } }, where)
                end
            end
        end
        j.sittings = ns.Sittings.Lines({ { from = start, to = start + 149 } })
        mock.now = start + 150
        if activity == "quietRoad" and variant == "roadNote" then
            local road = j.travels[1]
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "travel:" .. road.diaryRecordID, at = road.t },
                "I marked the shallow bank.")
        elseif variant == "note" then
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "scene-fixture-note", at = start + 63 }, "I stopped to fix my boot.")
        elseif variant == "interleaved" then
            j.levels[13] = { at = start + 60 }
        elseif correctTrade then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            local editions = assert(ns.PublishedBook.Editions(ns.ownGUID))
            local certified
            for _, edition in pairs(editions) do
                for _, part in ipairs(edition.parts) do
                    for _, block in ipairs(part.blocks) do
                        if block.text:find("I equipped Given Blade, which I’d received from Mira Reed.", 1, true) then
                            local wear, receipt = unpack(block.claims or {})
                            certified = block.claimsComplete and wear and wear.predicate == "item.worn" and receipt
                                and receipt.predicate == "item.received"
                                and wear.first == receipt.first and wear.last == receipt.last
                                and #wear.sources == 1 and #receipt.sources == 2
                                and wear.sources[1].ref == receipt.sources[1].ref
                                and wear.sources[1].ref ~= receipt.sources[2].ref
                        end
                    end
                end
            end
            assert(certified, "published wear and receipt must bind independently")
            local before = Copy(ns, start, false)
            assert(before:find("I equipped Given Blade, which I’d received from Mira Reed.", 1, true))
            local receipt = ns.Interactions.For("Player-4707-00000708")[1]
            if variant == "correctedWear" then
                j.upgrades[1].itemGUID = nil
                ns.Journey.Touch()
            elseif variant == "correctedQuantity" then
                receipt.context.received[2] = { link = receipt.context.received[1].link, slot = 2, count = 1 }
            else
                receipt.context.received[1].itemGUID = "Item-1-0-84"
            end
            ns.Touch()
        elseif variant == "settled" and activity ~= "gesture" then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            local fight = ns.CombatStories.List(j)[1]
            ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = "fight:" .. fight.diaryRecordID, at = fight.ended },
                "I used my last bandage after that.")
        end
        ns.Journey.Touch()
        local anchor = activity == "dungeonReturn" and start + 95 or start
        local main, page = Copy(ns, anchor, false)
        local expanded
        for _, item in ipairs(page.items) do
            if item.chapterKey == "outing-details" then expanded = Copy(ns, anchor, true); break end
        end
        local result = { label = activity, main = main, expanded = expanded }
        if activity == "observedGesture" then
            local function TargetHistory(guid)
                return #ns.History.Query(ns.ownGUID, { domain = "gestureObservations",
                    subject = { kind = "person", id = guid }, checkpoint = false }).rows
            end
            result.linkedTarget = TargetHistory(F.FRIEND.guid)
            result.wrongTarget = TargetHistory(F.PUG.guid)
            if variant == "unlinked" then
                mock.now = mock.now + ns.Sittings.GAP + 160
                ns.UI.YourDiary.BookText.Settle(mock.now)
                result.settledDetails = Copy(ns, anchor, true)
                assert(ns.Characters.Forget(F.FRIEND.guid))
                assert(ns.Characters.Forget(F.GARRICK.guid))
                result.forgottenDetails = Copy(ns, anchor, true)
            end
        end
        if activity == "travel" and variant == "ferryMixed" then
            -- Settle a copy with both names to exercise rewriting older readings.
            assert(ns.Diary.Add(unsavedPassenger, { quiet = true }))
            mock.now = mock.now + ns.Sittings.GAP + 120
            local diary = ns.UI.YourDiary
            diary.BookText.Settle(mock.now)
            result.settled = Copy(ns, anchor, false)
            assert(ns.Diary.Remove(unsavedPassenger, "keep"))
            local _, rewritePage = Copy(ns, anchor, false)
            local proposal = assert(diary.BookRewritePreview(rewritePage, rewritePage.recap.entries[rewritePage.open]))
            assert(diary.BookRewriteAccept(proposal))
            result.rewritten = Copy(ns, anchor, false)
        elseif activity == "gesture" and variant == "settled" then
            mock.now = mock.now + ns.Sittings.GAP + 160
            ns.UI.YourDiary.BookText.Settle(mock.now)
            result.settled = Copy(ns, anchor, false)
            j.smallFavors[1].name = "Water Breathing"
            ns.Journey.Touch()
            result.corrected = Copy(ns, anchor, false)
            result.correctedDetails = Copy(ns, anchor, true)
            local removed = table.remove(j.smallFavors, 1)
            ns.History.EraseRevision(ns.ownGUID, ns.History.Ref(removed))
            ns.Journey.Touch()
            result.removedAid = Copy(ns, anchor, false)
        elseif activity == "quietRoad" and variant == "legacyGap" then
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            j.travels[1].firstArrival = true
            ns.Journey.Touch()
            result.settled, page = Copy(ns, anchor, false)
            result.oldDetails = Copy(ns, anchor, true)
            local diary = ns.UI.YourDiary
            local proposal = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
            assert(diary.BookRewriteAccept(proposal))
            result.rewritten = Copy(ns, anchor, true)
        elseif activity == "quietRoad" and variant == "covered" then
            result.roadRef = ns.History.Ref(j.travels[1])
            mock.now = mock.now + ns.Sittings.GAP + 120
            ns.UI.YourDiary.BookText.Settle(mock.now)
            result.settled = Copy(ns, anchor, false)
            for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID) or {}) do
                for _, part in ipairs(edition.parts) do
                    for _, block in ipairs(part.blocks) do
                        if block.key == "travel" then result.roadBlock = block end
                    end
                end
            end
        end
        return result
    end)
    result.readings = readings
    return result
end

function Fixtures.Run(root, mock, addonRoot)
    mock = mock or dofile(root .. "/tests/wowmock.lua")
    local Wetlands = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
    local output = { Fixtures.Quest(root, mock, nil, addonRoot) }
    for _, case in ipairs(CASES) do
        local result, copied = Capture(mock, function()
            return Wetlands.Run(mock, addonRoot or root, root, case.key)
        end)
        output[#output + 1] = {
            key = case.key, label = case.label, turnedIn = case.turnedIn,
            main = result.main, expanded = result.expanded, facts = result.facts, readings = copied,
        }
    end
    mock.Reset()
    return output
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])WriterReadings%.lua$")
if here then
    local root = here .. "../.."
    local mock = dofile(root .. "/tests/wowmock.lua")
    if arg[1] == "--observed-gestures" then
        for _, case in ipairs({ "nearby", "localised", "contrast", "unlinked" }) do
            local result = Fixtures.ActivityScene(root, mock, "observedGesture", case, arg[2])
            io.write("## ", case, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded or result.main, "\n\n")
            if result.settledDetails then
                io.write("### Settled Details\n\n", result.settledDetails, "\n\n### After forgetting Alder Moss and Cheers\n\n", result.forgottenDetails, "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--gesture-context" then
        for _, case in ipairs({ "favor", "gift", "bow", "alone", "unrelated", "separate", "note", "settled" }) do
            local result = Fixtures.ActivityScene(root, mock, "gesture", case, arg[2])
            io.write("## ", case, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded or result.main, "\n\n")
            if result.settled then
                io.write("### Settled Copy\n\n", result.settled, "\n\n### Repaired Copy\n\n", result.corrected,
                    "\n\n### Repaired expanded Copy\n\n", result.correctedDetails,
                    "\n\n### Copy after removing the favour\n\n", result.removedAid, "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--travel-sequence" then
        assert(not arg[3], "expected --travel-sequence [addonRoot]")
        for _, variant in ipairs({ "errand", "exploring", "localExploring", "interruptedErrand", "notedErrand", "nextExploring",
                "settled", "flight", "differentPort", "leftPort", "ferryCompany",
            "differentCompanion", "notes", "sparse", "many" }) do
            local result = Fixtures.TravelSequence(root, mock, variant, arg[2])
            io.write("## ", variant, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded,
                "\n\n### Next outing\n\n", result.later, "\n\n")
            if result.laterExpanded then io.write("### Next outing Expanded Copy\n\n", result.laterExpanded, "\n\n") end
            if result.settled then
                io.write("### Settled Copy\n\n", result.settled, "\n\n### Regenerated Copy\n\n", result.rewritten,
                    "\n\n### Regenerated Expanded Copy\n\n", result.rewrittenDetails, "\n\n")
            end
            if result.repaired then
                io.write("### Repaired Copy\n\n", result.repaired,
                    "\n\n### Repaired Expanded Copy\n\n", result.repairedDetails, "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--quest-endings" then
        assert(not arg[3], "expected --quest-endings [addonRoot]")
        for _, case in ipairs({ "witnessed", "witnessedMilestone", "jointWitness", "busy", "differentAttempt",
            "stages", "chronicleStages", "unlinkedStages" }) do
            local witness = case == "witnessed" or case == "jointWitness" or case == "witnessedMilestone"
            local result = witness and Fixtures.QuestDelivery(root, mock, case, arg[2])
                or Fixtures.QuestEndings(root, mock, case, arg[2])
            io.write("## ", case, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded, "\n\n")
            if result.settled then
                io.write("### Settled Copy\n\n", result.settled, "\n\n### Repaired Copy\n\n", result.corrected, "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--quest-delivery" then
        assert(not arg[3], "expected --quest-delivery [addonRoot]")
        for _, variant in ipairs({ "ironforge", "supplies", "completedEvent", "pickup", "otherPickup", "removedPickup",
            "interruptedPickup", "briefOnly", "noSubmission", "differentNpc",
            "differentCycle", "cancelled", "unconfirmed" }) do
            local result = Fixtures.QuestDelivery(root, mock, variant, arg[2])
            io.write("## ", variant, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded, "\n\n",
                "Captured brief: ", result.brief and result.brief.summary or "none", "\n",
                "Confirmed dialog item: ", result.item and (result.item.count .. " × " .. result.item.name) or "none", "\n\n")
            io.write("Recipient tooltip: ", result.tooltip, "\n\n")
            if result.correctedTooltip then io.write("Repaired tooltip: ", result.correctedTooltip, "\n\n") end
            if result.settled then
                io.write("### Settled Copy\n\n", result.settled, "\n\n")
                if result.regenerated then io.write("### Regenerated Copy\n\n", result.regenerated, "\n\n") end
                io.write("### Repaired Copy\n\n", result.corrected ~= "" and result.corrected or "Copy unavailable.",
                    "\n\n### Repaired expanded Copy\n\n",
                    result.correctedDetails ~= "" and result.correctedDetails or "Copy unavailable.", "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--archive-closure" then
        assert(not arg[3], "expected --archive-closure [addonRoot]")
        for _, variant in ipairs({ "forge", "signal", "broken", "unrelated", "open", "incomplete", "otherTime", "wrongBuild" }) do
            local result = Fixtures.ArchiveClosure(root, mock, arg[2], variant)
            io.write("## ", variant, "\n\n")
            for _, outing in ipairs(result.outings) do
                io.write("### Diary\n\n", outing.main, "\n\n### Expanded Copy\n\n", outing.expanded, "\n\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--westfall-chain" then
        assert(not arg[3], "expected --westfall-chain [addonRoot]")
        local result = Fixtures.WestfallChain(root, mock, arg[2])
        io.write("# Poison in the Soil across two outings\n\n",
            "The simulated archive records the ten hand-ins from Testing the Wells through Destruction in Deadmines.\n\n")
        for _, mode in ipairs({ "main", "expanded" }) do
            io.write(mode == "main" and "## Main Copy\n\n" or "## Expanded Copy\n\n",
                "| First outing | Second outing |\n| --- | --- |\n|")
            for _, outing in ipairs(result.outings) do
                local copy = outing[mode]:gsub("|", "\\|"):gsub("\n", "<br>")
                if outing.estimate then copy = "**" .. outing.estimate .. "**<br>" .. copy end
                io.write(" ", copy, " |")
            end
            io.write("\n\n")
        end
        io.write("## Recorded hand-ins\n\n| First outing | Second outing |\n| --- | --- |\n|")
        for _, outing in ipairs(result.outings) do
            local steps = {}
            for _, handIn in ipairs(outing.handIns) do
                steps[#steps + 1] = os.date("%H:%M", handIn.t) .. " · " .. handIn.title
            end
            io.write(" ", table.concat(steps, "<br>"), " |")
        end
        io.write("\n\n")
        io.write("## Diary links\n\n")
        for _, outing in ipairs(result.outings) do
            for _, link in ipairs(outing.links) do
                local destination = link.opened and os.date("%d %B", link.opened) or "unavailable"
                io.write("- ", os.date("%d %B", outing.day), " · **", link.label, "** → ", destination, "\n")
            end
        end
        return Fixtures
    end
    if arg[1] == "--quest-resumption" then
        assert(not arg[3], "expected --quest-resumption [addonRoot]")
        for _, variant in ipairs({ "namedFight", "anonymousFight", "closeFight", "interveningGift", "notedFight", "twoAttempts", "bookLore" }) do
            local result = Fixtures.QuestWithAnEnding(root, mock, variant, arg[2])
            io.write("## ", result.label, "\n\n", result.main, "\n\n### Expanded Copy\n\n", result.expanded, "\n\n")
            if result.settled then io.write("### Settled Copy\n\n", result.settled, "\n\n") end
            if result.settledDetails then io.write("### Settled expanded Copy\n\n", result.settledDetails, "\n\n") end
        end
        return Fixtures
    end
    if arg[1] == "--quest-passage" then
        assert(not arg[3], "expected --quest-passage [addonRoot]")
        io.write("# The Jasperlode Mine across two outings\n\n",
            "Both replays accept the quest and finish its objectives on the first date, then hand it in on the second. ",
            "The reward dialog supplies the recipient in the first replay.\n\n")
        for _, withRecipient in ipairs({ true, false }) do
            local result = Fixtures.QuestPassageOutings(root, mock, withRecipient, arg[2])
            io.write("## ", result.label, "\n\n")
            for index, moment in ipairs({ "After the first outing", "After the hand-in" }) do
                local outing = result.outings[index]
                io.write("### ", moment, "\n\n", outing.main, "\n\n#### Expanded Copy\n\n", outing.expanded, "\n\n")
            end
        end
        return Fixtures
    end
    local results = Fixtures.Run(root, mock, arg[1])
    results[#results + 1], results[#results + 2] = Fixtures.PartialProgress(root, mock, arg[1])
    results[#results + 1], results[#results + 2] = Fixtures.QuestStopScenes(root, mock, arg[1])
    for _, variant in ipairs({ "solo", "guest", "open", "note", "quiet", "quietCompany", "campNote", "road",
        "manuscript", "manuscriptNote", "differentRecipient", "manuscriptRecap", "recapNote", "objectEnding", "openManuscript", "missingRecipient" }) do
        results[#results + 1] = Fixtures.QuestWithAnEnding(root, mock, variant, arg[1])
    end
    local activities = { "travel", "gathering", "combat", "miningReturn", "craft", "fish", "wearTrade", "profession",
        "rare", "campsite", "favor" }
    for _, activity in ipairs(activities) do
        results[#results + 1] = Fixtures.ActivityScene(root, mock, activity, nil, arg[1])
    end
    io.write("# Dated diary readings\n\n")
    for _, result in ipairs(results) do
        io.write("## ", result.label, "\n\n", result.main, "\n\n")
        if result.expanded then io.write("### Expanded Copy\n\n", result.expanded, "\n\n") end
    end
end

return Fixtures
