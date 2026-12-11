-- Two short parties with the same stranger, through roster and quest capture.
local Fixture = {}

function Fixture.Run(root, addonRoot, mock, variant)
    mock.Reset()
    local F = dofile(root .. "/tests/fixtures.lua")
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local start = os.time({ year = 2026, month = 11, day = 25, hour = 13 })
    local companion = F.Like(F.STRANGER, { name = { "Anwen", "Brook" }, visible = true })
    local player = F.Like(F.SELF, { level = 30 })
    local quarry, npc = "Dark Iron Scout", 1056
    local combat = variant == "combat" or variant == "unmatchedKill"
    local later = variant == "nextDay" and 86400 or 7200
    local sharedQuest
    C_QuestLog.IsUnitOnQuest = function(_, id) return not combat and id == sharedQuest end
    QUEST_MONSTERS_KILLED = "%s slain: %d/%d"
    local function At(offset, place)
        mock.now, mock.monotonic = start + offset, 30000 + offset
        if place then mock.subZone = place end
    end
    At(0, "Saltspray Glen")
    mock.SetUnit("player", player)
    mock.mapID, mock.zone, mock.position = 1437, "Wetlands", { x = 0.41, y = 0.52 }
    mock.mapNames[mock.mapID] = mock.zone
    local ns = mock.LoadAddon(addonRoot)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    ns._test.SettleGroup()
    ns.Fire("SD_WORLD_SETTLED")
    local j = ns.Journey.Begin(ns.ownGUID, start, 30, mock.mapID)

    local function Group(offset, member)
        At(offset)
        mock.SetUnit("party1", member)
        mock.groupSize = member and 2 or 0
        mock.fire("GROUP_ROSTER_UPDATE")
    end
    local function Work(offset, id, title, expectsCompany)
        At(offset)
        sharedQuest = expectsCompany and id or nil
        local kind, name = combat and "monster" or "item", combat and quarry or "Sealed letter"
        local objective = { type = kind, text = combat and QUEST_MONSTERS_KILLED:format(name, 0, 1)
            or name .. ": 0/1", numFulfilled = 0, numRequired = 1, finished = false }
        mock.quests = { { questID = id, title = title, objectives = { objective } } }
        mock.fire("QUEST_ACCEPTED", 1, id)
        mock.RunTimers()
        if combat then
            At(offset + 10)
            mock.inCombat = true
            mock.fire("PLAYER_REGEN_DISABLED")
            mock.fire("QUEST_LOG_UPDATE")
            mock.RunTimers()
            At(offset + 12)
            local name = expectsCompany and quarry or "Dark Iron Guard"
            local target = { guid = ("Creature-0-1-1-1-%d-%012X"):format(npc, id), name = { name },
                isPlayer = false, hostile = true, inCombat = true }
            mock.SetUnit("target", target)
            mock.fire("PLAYER_TARGET_CHANGED")
            mock.fire("PARTY_KILL", companion.guid, target.guid)
        end
        At(offset + 15)
        objective.text = combat and QUEST_MONSTERS_KILLED:format(name, 1, 1) or name .. ": 1/1"
        objective.numFulfilled, objective.finished = 1, true
        mock.fire("QUEST_LOG_UPDATE")
        mock.RunTimers()
        if combat then
            At(offset + 20)
            mock.inCombat = false
            mock.fire("PLAYER_REGEN_ENABLED")
        end
        At(offset + 30)
        mock.fire("QUEST_TURNED_IN", id, 0, 0)
        mock.quests = {}
        mock.RunTimers()
    end

    Group(15, companion)
    Work(30, 94101, "A Letter for the Watch", true)
    if variant ~= "continuous" then Group(90) end
    At(later, "Greenwarden’s Grove")
    if variant ~= "continuous" then Group(later + 15, companion) end
    Work(later + 30, 94102, "A Parcel for the Mill", variant ~= "unrelated" and variant ~= "unmatchedKill")
    Group(later + 90)
    j.sittings = ns.Sittings.Lines({ { from = start, to = start + 180 },
        { from = start + later, to = start + later + 180 } })
    j.segments = {}
    for i, from in ipairs({ start, start + later }) do
        j.segments[i] = { kind = "stop", from = from, to = from + 180, seconds = 180, mapID = mock.mapID,
            subZone = i == 1 and "Saltspray Glen" or "Greenwarden’s Grove", x = 0.41, y = 0.52,
            levelFrom = 30, levelTo = 30, diaryRecordID = ns.NewJourneyID() }
    end
    At(later + 200)
    ns.Journey.Touch()
    local readings = {}
    for _, offset in ipairs({ 40, later + 40 }) do
        local main = Copy(ns, start + offset, false)
        if not readings[1] or readings[1].main ~= main then
            readings[#readings + 1] = { main = main, expanded = Copy(ns, start + offset, true) }
        end
    end
    return readings, { ns = ns, journey = j, start = start, companion = companion.guid }
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])PartyQuestMeetings%.lua$")
if here then
    local root = here .. "../.."
    local readings, case = Fixture.Run(root, arg[1] or root, dofile(root .. "/tests/wowmock.lua"), arg[2])
    for i, reading in ipairs(readings) do
        print("## Reading " .. i .. "\n\n" .. reading.main .. "\n\n### Expanded Copy\n\n" .. reading.expanded)
    end
    print("\n### Captured quest company")
    for _, rec in ipairs(case.ns.ChapterEvidence.List(case.journey)) do
        print(rec.t - case.start, rec.kind, rec.state, rec.title)
    end
    for _, row in ipairs(case.ns.Interactions.For(case.companion) or {}) do
        if row.type == "group_join" or row.type == "group_leave" then
            print(row.time - case.start, row.type, row.context and row.context.observed)
        end
    end
end

return Fixture
