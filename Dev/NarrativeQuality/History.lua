-- A fictional book with explicit gaps. Native-style inputs are fired through
-- the WoW mock; facts that need an upstream client signal the mock cannot
-- express are admitted at the same retained-history boundary as capture.
local History = {}

local DAY = 86400
local START = 1793541600 -- 1 November 2026, 14:00 UTC
local QUEST, TITLE = 94071, "The Signal at the Ford"
local NOTE = "The road was quiet until the reeds moved."
local RECIPE = "Signal Lantern"
local DAYS = { 1, 2, 4, 11, 25, 32, 33 }

function History.Run(root, addon, mock, options)
    options = options or {}
    local F = dofile(root .. "/tests/fixtures.lua")
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local diarist = F.Like(F.SELF, { level = 18, faction = { "Alliance", "Alliance" } })
    if options.otherOwner then diarist.guid = "Player-4707-0ABCDEF2" end
    local peer = F.Player{ guid = F.FRIEND.guid, options.rename and "Briar" or "Nella", "Fen",
        visible = true, isPlayer = true, race = "Human", faction = "Alliance", level = 18 }
    local remote = F.Player{ guid = F.STRANGER.guid, "Sedge", "Alder",
        visible = false, isPlayer = true, race = "Human", faction = "Alliance", level = 18 }
    local npc = { guid = "Creature-0-0-0-0-9407-000001", name = { "Elin" }, isPlayer = false }
    local namesake = { guid = "Creature-0-0-0-0-9408-000002", name = { "Elin" }, isPlayer = false }
    local home = { mapID = 1453, zone = "Stormwind City", subZone = "Trade District", x = .5, y = .5 }
    local marsh = { mapID = 1437, zone = "Wetlands", subZone = "Bluegill Marsh", x = .5, y = .5 }
    local harbour = { mapID = 1437, zone = "Wetlands", subZone = "Menethil Harbor", x = .6, y = .6 }
    local bank = { mapID = 1437, zone = "Wetlands", subZone = "Reedbank Ford", x = .48, y = .51 }
    local stops = { [1] = home, [32] = harbour, [33] = bank }
    local errors, hooks, bags = {}, {}, {}
    local wallet, offerer, questID = 100000, nil, nil
    local stock = { [1] = { id = 94081, name = "Lamp Oil", price = 3 },
        [2] = { id = 94082, name = "Plans: " .. RECIPE, price = 140 } }

    mock.Reset()
    geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    dofile(root .. "/Dev/Replay/Replay.lua").SetCalendar(mock, 0)
    GetMoney = function() return wallet end
    hooksecurefunc = function(parent, name, fn)
        if type(parent) == "string" then hooks[parent] = name else hooks[name] = fn end
    end
    BuyMerchantItem = function(index) hooks.BuyMerchantItem(index) end
    GetMerchantItemLink = function(index)
        local item = stock[index]
        return ("|Hitem:%d|h[%s]|h"):format(item.id, item.name)
    end
    C_MerchantFrame = { GetItemInfo = function(index)
        return { price = stock[index].price, stackCount = 1, hasExtendedCost = false }
    end }
    C_Item.GetItemCount = function(id) return bags[id] or 0 end
    AcceptResurrect = function() hooks.AcceptResurrect() end
    ResurrectGetOfferer = function() return offerer end
    UnitIsDeadOrGhost = function(unit) return unit == "player" and mock.dead == true end
    GetQuestID = function() return questID end
    GetQuestText = function() return "Take a signal lantern to the ford." end
    GetObjectiveText = function() return "Bring a Signal Lantern to Elin." end
    ERR_ZONE_EXPLORED = "Discovered: %s"
    C_QuestLog.GetTitleForQuestID = function(id) if id == QUEST then return TITLE end end

    local function At(at, where)
        mock.now, mock.monotonic = at, at - START + 3600
        mock.mapID, mock.zone, mock.subZone = where.mapID, where.zone, where.subZone
        mock.position = { x = where.x, y = where.y }
    end

    At(START, home)
    mock.mapNames[1453], mock.mapNames[1437] = home.zone, marsh.zone
    mock.SetUnit("player", diarist)
    local ns = mock.LoadAddon(addon)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    DEFAULT_CHAT_FRAME.AddMessage = function() end
    local owner = assert(ns.ownGUID)
    assert(owner == diarist.guid and not ns.dbReadOnly, "fixture did not open its owner")
    local route = assert(ns.Journey.Begin(owner, START, 18, home.mapID))
    ns.Characters.Observe(peer.guid, { first = peer.name[1], surname = peer.name[2] })
    ns.Characters.Observe(remote.guid, { first = remote.name[1], surname = remote.name[2] })
    ns.Diary.Add(peer.guid, { quiet = true })
    ns.Fire("SD_WORLD_SETTLED")

    local sittings, readings, checkpoints, receipts = {}, {}, {}, {}
    local function Stop(from, where, level)
        local stop = { kind = "stop", from = from, to = from + 720, seconds = 720,
            levelFrom = level, levelTo = level, mapID = where.mapID, subZone = where.subZone,
            x = where.x, y = where.y, r = 20, diaryRecordID = ns.NewJourneyID() }
        route.segments[#route.segments + 1] = stop
        ns.Journey.RecordRevision(route, stop, "route")
        sittings[#sittings + 1] = { from = from, to = stop.to, id = ns.NewJourneyID(),
            entryID = ns.NewJourneyID() }
        route.sittings = ns.Sittings.Lines(sittings)
        ns.Journey.Touch()
    end

    local function Shop(at, where, index)
        At(at, where)
        mock.SetUnit("npc", npc)
        mock.fire("MERCHANT_SHOW")
        BuyMerchantItem(index)
        local item = stock[index]
        wallet = wallet - item.price
        bags[item.id] = (bags[item.id] or 0) + 1
        mock.fire("PLAYER_MONEY")
        mock.fire("BAG_UPDATE_DELAYED")
        if options.duplicates then
            mock.fire("BAG_UPDATE_DELAYED")
            mock.fire("PLAYER_MONEY")
        end
        mock.now = mock.now + 1
        mock.RunTimers()
        mock.fire("MERCHANT_CLOSED")
    end

    local function Group(at, where, open)
        At(at, where)
        mock.groupSize = open and 3 or 0
        mock.SetUnit("party1", open and peer or nil)
        mock.SetUnit("party2", open and remote or nil)
        mock.fire("GROUP_ROSTER_UPDATE")
    end

    local function Trade(at, where, serial)
        local context = { tradeId = serial,
            given = { { name = "Wool Cloth", link = "|cff1eff00|Hitem:2592|h[Wool Cloth]|h|r", count = 2, slot = 1 } },
            received = { { name = "Linen Cloth", link = "|Hitem:2589|h[Linen Cloth]|h", count = 1, slot = 1 } } }
        return ns.Interactions.Add(peer.guid, "trade", { time = at, where = where, context = context })
    end

    local nextFoe = 0
    local function Fight(at, where, aid, fatal)
        At(at, where)
        mock.inCombat = true
        mock.fire("PLAYER_REGEN_DISABLED")
        for i, actor in ipairs({ diarist.guid, peer.guid }) do
            At(at + 12 + i, where)
            nextFoe = nextFoe + 1
            local foe = { guid = ("Creature-0-1-1-1-1693-%012X"):format(nextFoe),
                name = { "Marsh Crocolisk" }, isPlayer = false, hostile = true, inCombat = true,
                classification = "normal" }
            mock.SetUnit("target", foe)
            mock.SetUnit("targettarget", i == 1 and peer or diarist)
            mock.fire("PLAYER_TARGET_CHANGED")
            mock.fire("PARTY_KILL", actor, foe.guid)
            if options.duplicates then mock.fire("PARTY_KILL", actor, foe.guid) end
        end
        At(at + 30, where)
        if fatal then
            mock.dead = true
            mock.fire("PLAYER_DEAD")
        end
        mock.inCombat = false
        mock.SetUnit("target", nil)
        mock.SetUnit("targettarget", nil)
        mock.fire("PLAYER_REGEN_ENABLED")
        mock.RunTimers()
        local fights = ns.CombatStories.List(route)
        local record = assert(fights[#fights], "combat event fixture did not retain an encounter")
        assert(record.started == at and record.ended == mock.now, "combat fixture bound the wrong attempt")
        if aid then
            local context = { evidence = 1, method = "meter", action = "heal", healed = 75,
                substantial = true, meterSession = 1, started = at, ended = at + 30, encounter = record.diaryRecordID,
                npcID = 1693, name = "Marsh Crocolisk" }
            -- The encounter detail and the interaction index view the same deed.
            -- Provide the owner-side deed in its own encounter to test reversal.
            if aid == "given" then
                ns.CombatStories.AddAid(record, { { at = at + 16, action = "heal",
                    recipient = peer.guid, substantial = true } })
            end
            ns.Interactions.Add(peer.guid, aid == "received" and ns.Witnesses.AID or "combat_aid_given",
                { time = at + 30, where = where, context = context })
        end
        return record
    end

    local function Outing(at)
        local ok, main, page = pcall(Copy, ns, at, false)
        assert(ok, date("%Y-%m-%d", at) .. " main Copy: " .. tostring(main))
        local expanded
        for _, item in ipairs(page.items) do
            if item.chapterKey == "outing-details" then expanded = Copy(ns, at, true); break end
        end
        return { main = main, expanded = expanded }
    end

    local function Note(at, when, words)
        local index = ns.JourneyDays.Build(route, ns.JourneyRecap.Context(owner, mock.now))
        local entry, k = ns.JourneyDays.OutingAt(index, at)
        local key = assert(ns.JourneyDays.OutingRef(entry.outings[k]))
        assert(ns.JournalMemories.SetOutingNote(owner, entry.day, when, words, key))
        return key
    end

    local function Tooltip(guid)
        return table.concat(mock.UnitTooltip(guid), "\n")
    end

    local retryKey
    for _, day in ipairs(DAYS) do
        local at = START + (day - 1) * DAY
        local where = stops[day] or marsh
        local level = day >= 25 and 19 or 18
        At(at, where)
        Stop(at, where, level)
        if day == 1 then
            Trade(at + 70, where, 1)
            Shop(at + 90, where, 1)
        elseif day == 2 then
            Group(at + 20, where, true)
            if not options.otherOwner then Fight(at + 200, where) end
            Group(at + 650, where, false)
        elseif day == 4 then
            At(at + 40, where)
            questID = QUEST
            mock.SetUnit("questnpc", npc)
            mock.quests = { { questID = QUEST, title = TITLE, objectives = {
                { type = "item", text = "Signal Lantern: 0/1", numFulfilled = 0, numRequired = 1, finished = false },
            } } }
            mock.fire("QUEST_DETAIL")
            mock.fire("QUEST_ACCEPTED", QUEST)
            Shop(at + 90, where, 1)
            Shop(at + 100, where, 2)
            ns.Journey.Append(route, "gathering", { t = at + 200, gatheredAt = at + 200, skill = "mining",
                outcome = "gathered", subject = "Copper Vein" }, where)
            if not (options.otherOwner or options.countOnly) then
                ns.Workmanship.Add(route, { t = at + 280, kind = "learn", recipeID = 94083, name = RECIPE,
                    itemID = 94084, profession = "Blacksmithing" }, where)
                ns.Workmanship.Add(route, { t = at + 340, kind = "craft", recipeID = 94083, itemID = 94084,
                    name = RECIPE, quantity = 1, profession = "Blacksmithing" }, where)
            end
            if not options.otherOwner then
                local objective = mock.quests[1].objectives[1]
                objective.text, objective.numFulfilled, objective.finished = "Signal Lantern: 1/1", 1, true
                At(at + 370, where)
                mock.fire("QUEST_LOG_UPDATE")
                mock.RunTimers()
            end
        elseif day == 11 then
            Group(at + 40, where, true)
            if not options.otherOwner then
                Fight(at + 170, where, options.reverse and "given" or "received", true)
                At(at + 220, where)
                offerer = peer.name[1] .. " " .. peer.name[2]
                mock.fire("RESURRECT_REQUEST", offerer)
                if not options.offerOnly then AcceptResurrect() end
                At(at + 224, where)
                mock.dead = false
                mock.fire("PLAYER_ALIVE")
                Fight(at + 300, where)
            end
            if options.noise then
                for i = 1, 32 do Trade(at + 340 + i * 4, where, 100 + i) end
            end
            Group(at + 650, where, false)
        elseif day == 25 then
            At(at + 190, where)
            diarist.level = level
            mock.fire("PLAYER_LEVEL_UP", level)
            if options.reorder then
                Shop(at + 320, where, 1)
                Trade(at + 270, where, 2)
            else
                Trade(at + 270, where, 2)
                Shop(at + 320, where, 1)
            end
        elseif day == 32 then
            At(at + 220, where)
            questID = QUEST
            mock.SetUnit("questnpc", npc)
            mock.fire("QUEST_COMPLETE")
            if options.conflict then mock.SetUnit("questnpc", namesake) end
            mock.fire("QUEST_TURNED_IN", QUEST, 230, 0)
            if options.duplicates then mock.fire("QUEST_TURNED_IN", QUEST, 230, 0) end
            mock.quests = {}
            ns.Campfire.Add(route, at + 470, where)
        else
            At(at + 180, where)
            mock.SetUnit("target", namesake) -- present without a quest or purchase receipt
            mock.fire("PLAYER_TARGET_CHANGED")
            mock.fire("CHAT_MSG_SYSTEM", "Discovered: " .. where.subZone)
            ns.Campfire.Add(route, at + 280, where)
            if options.extend then
                Trade(at + 250, where, 3)
                ns.Interactions.Add(peer.guid, "campfire", { time = at + 280, where = where,
                    context = { nearby = true } })
            end
        end
        At(at + 740, where)
        if day == 11 then
            retryKey = Note(at, at + 240, NOTE)
            checkpoints.afterRetry = Tooltip(peer.guid)
        end
        if day == 4 then checkpoints.openQuest = Outing(at) end
        if day == 32 then Note(at, at + 470, "I stayed by the harbour a little longer.") end
    end

    local day11, day32 = START + 10 * DAY, START + 31 * DAY
    mock.now = mock.now + ns.Sittings.GAP + 180
    ns.UI.YourDiary.BookText.Settle(mock.now)
    assert(ns.PublishedBook.Get(owner, retryKey), "the retry fixture must reach settled Copy")

    local NPC = ns.CreatureHistory.NPCMilestones(owner, 9407)
    local handIn
    receipts.milestones = {}
    for _, row in ipairs(NPC) do
        receipts.milestones[#receipts.milestones + 1] = ("%s / %s / %s"):format(row.npcID, row.kind, row.title)
        if row.kind == "questTurnIn" then handIn = assert(row.ref) end
    end
    receipts.purchases = {}
    for _, row in ipairs(route.npcCommerce or {}) do
        receipts.purchases[#receipts.purchases + 1] = ("%s / %s / %s"):format(row.npcID, row.title, row.cost)
    end
    receipts.fights = {}
    for _, fight in ipairs(ns.CombatStories.List(route)) do
        local kills = {}
        for _, deed in ipairs(fight.aids or {}) do
            if deed.action == "kill" then
                kills[#kills + 1] = (deed.actor == peer.guid and "companion" or "diarist")
                    .. " / " .. tostring(deed.name)
            end
        end
        receipts.fights[#receipts.fights + 1] = ("%s / %s / encounter kill facts: %s"):format(
            date("%d %b %H:%M:%S", fight.started), fight.result, table.concat(kills, ", "))
    end
    receipts.peerKills, receipts.trades = 0, 0
    for _, row in ipairs(ns.Interactions.For(peer.guid) or {}) do
        if row.type == "trade" then receipts.trades = receipts.trades + 1 end
        if row.type == ns.Witnesses.AID and row.context and row.context.action == "kill" then
            receipts.peerKills = receipts.peerKills + 1
        end
    end
    receipts.resurrection = (route.resurrections or {})[1]
    receipts.handIn = handIn
    receipts.wrongOwner = #ns.CreatureHistory.NPCMilestones("Player-4707-0FFFFFFF", 9407)
    receipts.questStates = {}
    for _, row in ipairs(route.questEpisodes or {}) do
        if row.questID == QUEST then
            receipts.questStates[#receipts.questStates + 1] = ("%s / %s / recipient %s"):format(
                date("%d %b", row.t), row.state, row.handInNpcID or "unknown")
            if row.state == "turnedIn" then receipts.questResult = row end
        end
    end
    receipts.discovery = (route.travelMilestones or {})[1]

    local subject, memoir = ns.UI.YourDiary.SubjectHistory, { kind = "memoir", id = owner }
    local written
    assert(subject.Write(owner, memoir, function() return true end, function(ok) written = ok end),
        "the memoir could not begin")
    for _ = 1, 16 do
        if written ~= nil then break end
        mock.RunTimers()
    end
    assert(written, "the memoir did not finish writing")
    local manuscript = assert(subject.Reading(owner, memoir))
    assert(manuscript.edition, "the memoir did not publish")
    readings.memoir = subject.Copy(manuscript)
    readings.outings = {}
    for _, day in ipairs(DAYS) do readings.outings[day] = Outing(START + (day - 1) * DAY) end
    readings.companion, readings.rosterOnly = Tooltip(peer.guid), Tooltip(remote.guid)
    readings.npc, readings.namesake = Tooltip(npc.guid), Tooltip(namesake.guid)

    if options.repair then
        local source = assert(handIn, "the hand-in did not retain a source: " .. table.concat(receipts.milestones, ", "))
        assert(ns.History.EraseRevision(owner, source), "the synthetic source could not be erased")
        readings.repairedNpc = Tooltip(npc.guid)
        readings.repairedHandIn = Outing(day32)
        readings.repairedRetry = Outing(day11)
        readings.repairedMemoir = subject.Copy(assert(subject.Reading(owner, memoir)))
        receipts.erased = not ns.History.Resolve(owner, source)
    end
    assert(#errors == 0, errors[1])
    return { readings = readings, checkpoints = checkpoints, receipts = receipts, days = DAYS,
        title = TITLE, note = NOTE, peer = peer.name[1] .. " " .. peer.name[2] }
end

return History
