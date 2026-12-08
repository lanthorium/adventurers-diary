-- Fictional combat sessions through the native events and the diary's Copy action.
local Fixture = {}

function Fixture.Run(mock, addonRoot, root, variants, repair)
    mock.Reset()
    local F = dofile(root .. "/tests/fixtures.lua")
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local catalog, rows, spells = {}, {}, {}
    local types = { DamageDone = 0, HealingDone = 2, Absorbs = 4, Interrupts = 5, Dispels = 6, DamageTaken = 7 }
    Enum.DamageMeterType = types
    _G.C_DamageMeter = {
        GetAvailableCombatSessions = function()
            local sessions = {}
            for id, duration in pairs(catalog) do
                sessions[#sessions + 1] = { sessionID = id, durationSeconds = duration }
            end
            return sessions
        end,
        GetCombatSessionFromID = function(id, kind)
            if mock.inCombat then return mock.secret({}) end
            return { combatSources = rows[id] and rows[id][kind] or {}, durationSeconds = catalog[id] }
        end,
        GetCombatSessionSourceFromID = function(id, kind, guid)
            assert(kind == types.Interrupts and guid == F.SELF.guid)
            return { combatSpells = spells[id] or {} }
        end,
    }
    _G.C_Spell = { GetSpellName = function(id) return ({ [72] = "Shield Bash", [6552] = "Pummel" })[id] end }

    local start = os.time{ year = 2026, month = 11, day = 25, hour = 14, min = 0 }
    local function At(offset)
        mock.now, mock.monotonic = start + offset, 3600 + offset
    end
    At(0)
    mock.mapID, mock.zone, mock.subZone = 1437, "Wetlands", "Saltspray Glen"
    mock.mapNames[mock.mapID] = mock.zone
    mock.position = { x = 0.51, y = 0.53 }
    mock.SetUnit("player", F.SELF)
    local ns = mock.LoadAddon(addonRoot)
    local errors = {}
    geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
    local j = ns.Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
    ns.Fire("SD_WORLD_SETTLED")
    local sittings, readings = {}, {}
    j.segments = {}
    for i, variant in ipairs(variants) do
        local offset, quest = (i - 1) * 86400, 91000 + i
        local id, other = 100 + i * 2, 101 + i * 2
        local spell = variant == "second" and 6552 or 72
        local title = variant == "second" and "Orders for the Garrison" or "A Basket for the Inn"
        local questScene = variant == "quest" or variant == "second" or variant == "pet"
        local objective = { type = "monster", text = "Gnolls: 1/2", numFulfilled = 1, numRequired = 2, finished = false }
        At(offset)
        if i > 1 then
            mock.fire("PLAYER_ENTERING_WORLD", false, false)
            mock.RunTimers()
        end
        catalog[id] = variant == "stale" and 10 or nil
        mock.fire("DAMAGE_METER_CURRENT_SESSION_UPDATED")
        if questScene then
            mock.quests = { { title = title, questID = quest, objectives = { objective } } }
            mock.fire("QUEST_ACCEPTED", 1, quest)
            mock.RunTimers()
        end
        At(offset + 20)
        mock.inCombat = true
        mock.fire("PLAYER_REGEN_DISABLED")
        if questScene then
            At(offset + 25)
            objective.numFulfilled, objective.finished, objective.text = 2, true, "Gnolls: 2/2"
            mock.fire("QUEST_LOG_UPDATE")
            mock.RunTimers()
        end
        local function Stat(amount)
            return { isLocalPlayer = true, sourceGUID = F.SELF.guid, totalAmount = amount }
        end
        local damage = Stat(385 + i)
        local unrelated = { isLocalPlayer = false, sourceGUID = F.FRIEND.guid, totalAmount = 99999 }
        rows[id] = {
            [types.DamageDone] = { unrelated, damage },
            [types.DamageTaken] = { Stat(81) },
            [types.HealingDone] = { Stat(132) },
            [types.Absorbs] = { Stat(45) },
            [types.Interrupts] = { Stat(1) },
            [types.Dispels] = { Stat(2) },
        }
        if variant == "restricted" then
            rows[id][types.DamageDone] = { Stat(mock.secret(99999)), unrelated }
            rows[id][types.HealingDone] = { Stat(132), Stat(132) }
        end
        spells[id] = { { spellID = spell, totalAmount = 1, creatureName = variant == "pet" and "Felhunter" or "" } }
        At(offset + 30)
        mock.inCombat = false
        mock.fire("PLAYER_REGEN_ENABLED")
        if variant == "overlap" then
            catalog[other] = 10
            mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", types.DamageDone, other)
            catalog[other] = nil
        end
        if variant ~= "recover" then
            catalog[id] = variant == "oversized" and 90 or 10
            mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", types.DamageDone, id)
        end
        if variant == "reset" then mock.fire("DAMAGE_METER_RESET") end
        if variant == "nextFight" then
            mock.inCombat = true
            mock.fire("PLAYER_REGEN_DISABLED")
        end
        local wait = variant == "close" and 1 or 6
        for second = 1, wait do
            At(offset + 30 + second)
            mock.RunTimers()
        end
        if variant == "nextFight" then
            At(offset + 40)
            mock.inCombat = false
            mock.fire("PLAYER_REGEN_ENABLED")
            At(offset + 42)
            mock.inCombat = true
            mock.fire("PLAYER_REGEN_DISABLED")
            -- The skipped pull's session arrives during the third pull,
            -- whose duration is also ten seconds.
            rows[other], catalog[other] = rows[id], 10
            mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", types.DamageDone, other)
            At(offset + 52)
            mock.inCombat = false
            mock.fire("PLAYER_REGEN_ENABLED")
            for _ = 1, 5 do mock.RunTimers() end
        elseif variant == "recover" then
            local function BeforeLeaving(from, session, amount)
                At(offset + from)
                mock.inCombat = true
                mock.fire("PLAYER_REGEN_DISABLED")
                At(offset + from + 10)
                rows[session] = { [types.HealingDone] = { Stat(amount) } }
                mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", types.HealingDone, session)
                catalog[session] = 10
                mock.inCombat = false
                mock.fire("PLAYER_REGEN_ENABLED")
                mock.RunTimers()
            end
            BeforeLeaving(42, other, 254)
            BeforeLeaving(54, id + 1000, 381)
        elseif variant == "close" then
            At(offset + 32)
            mock.inCombat = true
            mock.fire("PLAYER_REGEN_DISABLED")
            At(offset + 42)
            mock.inCombat = false
            mock.fire("PLAYER_REGEN_ENABLED")
            rows[other], catalog[other] = { [types.HealingDone] = { Stat(252) } }, 10
            mock.fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", types.HealingDone, other)
            for _ = 1, 5 do mock.RunTimers() end
        end
        if questScene then
            At(offset + 48)
            mock.fire("QUEST_TURNED_IN", quest, 0, 0)
            mock.quests = {}
        end
        local sitting = { from = start + offset, to = start + offset + 70 }
        sittings[#sittings + 1] = sitting
        j.segments[#j.segments + 1] = { kind = "stop", from = sitting.from, to = sitting.to,
            seconds = 70, mapID = mock.mapID, subZone = mock.subZone, x = 0.51, y = 0.53,
            r = 20, levelFrom = 12, levelTo = 12, diaryRecordID = ns.NewJourneyID() }
        readings[i] = { start = sitting.from, sessionID = id, nextSessionID = other, scenario = variant }
    end
    j.sittings = ns.Sittings.Lines(sittings)
    At(#variants * 86400)
    ns.Journey.Touch()
    for _, reading in ipairs(readings) do
        reading.main = Copy(ns, reading.start, false)
        if reading.scenario == "quest" or reading.scenario == "second" or reading.scenario == "quiet"
            or reading.scenario == "restricted" or reading.scenario == "pet" or reading.scenario == "close"
            or reading.scenario == "recover" then
            reading.expanded = Copy(ns, reading.start, true)
        end
    end
    local fights = ns.CombatStories.List(j)
    if repair then
        local first = readings[1]
        local diary = ns.UI.YourDiary
        diary.BookText.Settle(mock.now)
        local sealed, page = Copy(ns, first.start, false)
        local outing = page.recap.entries[page.open].outings[page.piece]
        local key = ns.JourneyDays.OutingRef(outing)
        assert(ns.PublishedBook.Get(ns.ownGUID, key), "the first outing did not settle")
        first.sealed = sealed
        local fight = assert(fights[1])
        fight.combatTotals.interruptSpellID = nil
        ns.Journey.Revise(j, "combatEncounters", fight)
        first.repaired = Copy(ns, first.start, false)
        first.repairedDetails = Copy(ns, first.start, true)
    end
    assert(#errors == 0, errors[1])
    return readings, fights
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
if script and script:match("CombatMeterCopy%.lua$") then
    local root = assert(script:match("^(.*[/])tests/fixtures/CombatMeterCopy%.lua$") or "./")
    local readings = Fixture.Run(dofile(root .. "/tests/wowmock.lua"), arg[1] or root, root,
        { "quest", "second", "quiet" })
    for _, reading in ipairs(readings) do
        print(reading.scenario .. "\n" .. reading.main .. "\n")
        if reading.expanded then print(reading.expanded .. "\n") end
    end
end
return Fixture
