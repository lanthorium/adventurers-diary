-- Fictional Wetlands outing through the real addon and its Copy action.
-- luajit tests/fixtures/WetlandsCopy.lua [addonRoot] [main|details|facts] [variant]
local Wetlands = {}

local MAP = 1437
local QUEST = 90120
local TITLE = "A Dispatch for Menethil"

function Wetlands.Copy(ns, start, expanded, letter, trace)
    local diary = ns.UI.YourDiary
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage()
    local page = ns.UI.JourneyPage()
    if not page.daily then diary.ToggleOrder() end
    assert(diary.OpenOutingAt(start), "the Wetlands outing did not open")
    local detailScope
    for _, item in ipairs(page.items) do
        if item.chapterKey == "outing-details" then
            detailScope = item.detailScope
            if (page.outingDetails == detailScope) ~= expanded then item.action() end
            break
        end
    end
    assert((detailScope ~= nil and page.outingDetails == detailScope) == expanded, "the requested Copy view did not open")

    local previous = StaticPopup_Show
    local box = {
        SetMultiLine = function() end,
        SetFocus = function() end,
        HighlightText = function() end,
        SetText = function(self, copied) self.text = copied end,
    }
    StaticPopup_Show = function(which, ...)
        if which ~= "ADVENTURERS_DIARY_COPY_OUTING" then return previous(which, ...) end
        return { EditBox = box }
    end
    local ok, err = pcall(function()
        local action = assert(diary.OutingCopyItem(page, page.recap.entries[page.open], letter, trace), "the outing has no Copy action")
        action.action()
    end)
    StaticPopup_Show = previous
    assert(ok, err)
    assert(box.text, "the Copy action did not fill its edit box")
    return box.text, page, box
end

function Wetlands.Capture(mock, addonRoot, toolRoot, variant, quest)
    mock.Reset()
    local questID, questTitle = QUEST, TITLE
    if quest then questID, questTitle = quest.id, quest.title end
    -- Party membership is known, and this errand belongs to the narrator.
    C_QuestLog = setmetatable({ IsUnitOnQuest = function() return false end }, { __index = C_QuestLog })
    local F = dofile(toolRoot .. "/tests/fixtures.lua")
    local player = F.Like(F.SELF, { level = 30 })
    local mira = F.Player{ guid = "Player-4707-00000711", "Mira", "Reed", fullName = true,
        class = "MAGE", race = "Human", sex = 3, level = 30, faction = "Alliance" }
    local alder = F.Player{ guid = "Player-4707-00000712", "Alder", "Moss", fullName = true,
        class = "WARRIOR", race = "Human", sex = 2, level = 29, faction = "Alliance" }
    local bram = F.Player{ guid = "Player-4707-00000713", "Bram", "Ash", fullName = true,
        class = "WARRIOR", race = "Human", sex = 2, level = 31, faction = "Alliance" }
    player.faction = { "Alliance", "Alliance" }

    local start = os.time{ year = 2026, month = 11, day = 27, hour = 14, min = 0, sec = 0 }
    local function At(offset)
        mock.now, mock.monotonic = start + offset, 3600 + offset
    end
    At(0)
    mock.mapID, mock.zone, mock.subZone = MAP, "Wetlands", "Saltspray Glen"
    mock.mapNames[MAP] = mock.zone
    mock.position = { x = 0.51, y = 0.53 }
    mock.world = { x = -3100, y = -1100, inst = 0 }
    mock.quests = {}
    mock.SetUnit("player", player)

    local ns = mock.LoadAddon(addonRoot)
    local errors = {}
    geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
    local journey = ns.Journey.Begin(ns.ownGUID, start, 30, MAP)
    ns.Fire("SD_WORLD_SETTLED")

    local function Join(offset, slot, person)
        At(offset)
        mock.SetUnit("party" .. slot, person)
        mock.groupSize = slot + 1
        mock.fire("GROUP_ROSTER_UPDATE")
    end
    local function Fight(offset)
        At(offset)
        mock.inCombat = true
        mock.fire("PLAYER_REGEN_DISABLED")
    end
    local nextFoe = 0
    local function Kill(offset, foe, actor, patient)
        At(offset)
        nextFoe = nextFoe + 1
        local creature = { guid = ("Creature-0-1-1-1-%d-%012X"):format(foe.id, nextFoe),
            name = { foe.name }, isPlayer = false, hostile = true, inCombat = true,
            classification = foe.rank or "normal" }
        mock.SetUnit("target", creature)
        mock.SetUnit("targettarget", patient)
        mock.fire("PLAYER_TARGET_CHANGED")
        mock.fire("PARTY_KILL", actor.guid, creature.guid)
    end
    local function Finish(offset)
        At(offset)
        mock.inCombat = false
        mock.SetUnit("target", nil)
        mock.SetUnit("targettarget", nil)
        mock.fire("PLAYER_REGEN_ENABLED")
        mock.RunTimers()
    end

    local tunneler = { id = 1051, name = "Dark Iron Tunneler" }
    local sapper = { id = 1052, name = "Dark Iron Saboteur" }
    local dwarf = { id = 1053, name = "Dark Iron Dwarf" }
    Join(15, 1, mira)
    Fight(30)
    Kill(35, tunneler, mira, player)
    Kill(40, sapper, player, mira)
    Finish(48)
    Join(58, 2, alder)
    Fight(66)
    Kill(70, tunneler, player, mira)
    Kill(74, dwarf, alder, player)
    Finish(81)
    At(92)
    mock.SetUnit("party1", alder)
    mock.SetUnit("party2", bram)
    mock.SetUnit("focus", mira)
    mock.fire("GROUP_ROSTER_UPDATE")

    At(94)
    local objective = { type = "item", text = "Dispatch: 0/1", numFulfilled = 0, numRequired = 1, finished = false }
    mock.quests = { { questID = questID, title = questTitle, objectives = { objective } } }
    mock.fire("QUEST_ACCEPTED", 1, questID)
    mock.RunTimers()
    Fight(98)
    At(100)
    mock.fire("QUEST_LOG_UPDATE")
    mock.RunTimers()
    local recurringHunt = variant and variant:match("^recurringHunt")
    local changedFighters = variant == "recurringHuntDifferentCompanion"
    local creditedParty = variant == "partyHunt" or variant == "partyOnlyHunt" or recurringHunt
    local changedParty = variant == "partyChanged"
    local overlap = variant == "partyOverlap"
    local noObjective = variant == "partyCompanyNoObjective"
    local partyFight = variant == "partyCompany" or noObjective or creditedParty or variant == "partyContrast" or changedParty or overlap
    if partyFight then
        dwarf = variant == "recurringHuntGuard" and { id = 1055, name = "Dark Iron Guard", rank = "elite" }
            or { id = dwarf.id, name = dwarf.name, rank = "elite" }
        if creditedParty then
            Kill(106, dwarf, bram, player)
            Kill(107, dwarf, alder, player)
        else
            local foe = variant == "partyContrast" and { id = sapper.id, name = sapper.name, rank = "elite" } or dwarf
            Kill(106, foe, player, bram)
            if changedParty then
                At(107)
                mock.SetUnit("party2", nil)
                mock.groupSize = 2
                mock.fire("GROUP_ROSTER_UPDATE")
                mock.RunTimers()
            end
        end
    else
        Kill(106, sapper, bram, mira)
    end
    Kill(overlap and 106 or 109, dwarf, player, overlap and bram or alder)
    local sourcePlan = variant == "sourcePlan"
    local lateObjective = variant == "lateObjective" or variant == "lateNoHandIn" or variant == "partyOnlyHunt" or sourcePlan
    if lateObjective then Finish(115) end
    if recurringHunt then
        Finish(115)
        if variant == "recurringHuntDiscovery" then
            At(119)
            local template = _G.ERR_ZONE_EXPLORED
            _G.ERR_ZONE_EXPLORED = "Discovered: %s"
            mock.fire("CHAT_MSG_SYSTEM", "Discovered: The Marsh Path")
            _G.ERR_ZONE_EXPLORED = template
        end
        Fight(123)
        local foe = variant == "recurringHuntDifferentFoe" and { id = 1055, name = "Dark Iron Guard", rank = "elite" } or dwarf
        Kill(125, foe, bram, player)
        if not changedFighters then Kill(127, foe, alder, player) end
        Kill(131, foe, player, alder)
        Finish(137)
    end
    if sourcePlan then
        At(118)
        assert(ns.ReadingSources.CaptureDialogue({}, { speaker = "Keeper Maren", locale = "enUS",
            where = { mapID = MAP, subZone = mock.subZone },
            text = "Saltspray Glen once served as a watch post for boats headed to Menethil." }))
    end
    At(recurringHunt and 142 or lateObjective and 120 or 111)
    if not noObjective then
        objective.text, objective.numFulfilled, objective.finished = "Dispatch: 1/1", 1, true
        mock.fire("QUEST_LOG_UPDATE")
        mock.RunTimers()
    end
    if not (lateObjective or recurringHunt) then Finish(115) end

    if variant == "publication" then
        Fight(124)
        Kill(128, tunneler, bram, mira)
        Kill(133, { id = 1054, name = "Dark Iron Lookout" }, bram, mira)
        Finish(145)
    end

    At(171)
    local movedHandIn = variant == "movedHandIn"
    if movedHandIn then mock.subZone = "Greenwarden’s Grove" end
    if variant ~= "noHandIn" and variant ~= "lateNoHandIn" then mock.fire("QUEST_TURNED_IN", questID, 0, 0) end
    mock.quests = {}
    mock.RunTimers()

    -- A normalized route stop supplies the intended outing bounds. All
    -- roster, fight, kill and quest facts above went through the event hooks.
    local stop = { kind = "stop", from = start, to = start + 230, seconds = 230,
        mapID = MAP, subZone = "Saltspray Glen", x = 0.51, y = 0.53, r = 20, levelFrom = 30, levelTo = 30,
        diaryRecordID = ns.NewJourneyID() }
    journey.segments = { stop }
    if movedHandIn then
        stop.to, stop.seconds = start + 145, 145
        journey.segments[2] = { kind = "stop", from = start + 160, to = start + 230, seconds = 70,
            mapID = MAP, subZone = mock.subZone, x = 0.57, y = 0.56, r = 20, levelFrom = 30, levelTo = 30,
            diaryRecordID = ns.NewJourneyID() }
    end
    journey.sittings = ns.Sittings.Lines({ { from = start, to = start + 230 } })
    At(240)
    ns.Journey.Touch()
    local facts = {}
    local directed, routine, grouped = 0, 0, 0
    local fights, witnessAid = ns.CombatStories.List(journey), ns.Witnesses.AID
    for _, fight in ipairs(fights) do
        for _, fact in ipairs(fight.aids or {}) do
            if fact.action == "kill" and fact.actor then directed = directed + 1 end
            if fact.action == "kill" and not fact.actor and fact.grouped then routine = routine + 1 end
        end
    end
    for _, person in ipairs({ mira, alder, bram }) do
        for _, row in ipairs(ns.Interactions.For(person.guid) or {}) do
            if row.type == "group_join" then grouped = grouped + 1 end
            if row.type == witnessAid and row.context and row.context.action == "kill" then routine = routine + 1 end
        end
    end
    facts[#facts + 1] = ("fights=%d routine kills=%d directed kills=%d roster joins=%d")
        :format(#fights, routine, directed, grouped)
    local expectedRoutine = creditedParty and 7 or partyFight and 6 or 5
    if recurringHunt then expectedRoutine = expectedRoutine + (changedFighters and 2 or 3) end
    local expectedDirected = partyFight and 0 or variant == "publication" and 3 or 1
    assert(routine == expectedRoutine and directed == expectedDirected and grouped == 3, facts[1])
    for _, quest in ipairs(journey.questEpisodes or {}) do
        facts[#facts + 1] = quest.state .. ": " .. quest.title
    end
    return { ns = ns, start = start, journey = journey, errors = errors, facts = table.concat(facts, "\n"),
        observations = { fights = fights, witnessAid = witnessAid, people = { mira.guid, alder.guid, bram.guid } } }
end

function Wetlands.Run(mock, addonRoot, toolRoot, variant)
    local capture = Wetlands.Capture(mock, addonRoot, toolRoot, variant)
    local main = Wetlands.Copy(capture.ns, capture.start, false)
    local details = Wetlands.Copy(capture.ns, capture.start, true)
    assert(#capture.errors == 0, capture.errors[1])
    return { start = capture.start, main = main, expanded = details, facts = capture.facts,
        observations = capture.observations }
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])WetlandsCopy%.lua$")
if here then
    local root = here .. "../.."
    local result = Wetlands.Run(dofile(root .. "/tests/wowmock.lua"), arg[1] or root, root, arg[3])
    local mode = arg[2] or "main"
    assert(mode == "main" or mode == "details" or mode == "facts", "expected main, details, or facts")
    print(result[mode == "details" and "expanded" or mode])
end
return Wetlands
