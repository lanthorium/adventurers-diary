local T = ...
local mock, F, Eq, Check = T.mock, T.F, T.Eq, T.Check
local Trace = dofile("Dev/Replay/Trace.lua")
local Replay = dofile("Dev/Replay/Replay.lua")

local epoch, started = 1800000000, 1000
mock.now, mock.monotonic = epoch, started
mock.SetUnit("player", F.SELF)
mock.mapID, mock.zone = 1436, "Westfall"
mock.subZone = "Moonbrook"
mock.world = { x = -10750, y = 1520, inst = 0 }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
dofile("Dev/Replay/Collector/AdventurersDiaryRecorder/Recorder.lua")
local command = SlashCmdList.ADVENTURERSDIARYRECORDER
command("start")
local tick = mock.tickers[1].fn

local function At(ms, event)
    mock.monotonic = started + ms / 1000
    if event then mock.fire(event) else tick() end
end

T.Section("a party forms, enters a dungeon, and loses access to one member")
mock.groupSize = 3
mock.SetUnit("party1", F.Like(F.STRANGER, { inGuild = true }))
mock.SetUnit("party2", F.GARRICK)
At(12000, "GROUP_ROSTER_UPDATE")
At(13000)
At(18000, "PLAYER_LEAVING_WORLD")
mock.inInstance, mock.mapID, mock.zone, mock.subZone = true, 291, "The Deadmines", ""
mock.SetUnit("party2", F.Like(F.GARRICK, { guid = mock.secret(F.GARRICK.guid) }))
At(26000, "PLAYER_ENTERING_WORLD")
At(27000, "GROUP_ROSTER_UPDATE")
At(29000)

T.Section("the roster recovers, moves to raid tokens, and changes again")
At(35000, "PLAYER_LEAVING_WORLD")
mock.inInstance, mock.mapID, mock.zone, mock.subZone = false, 1436, "Westfall", "Moonbrook"
mock.SetUnit("party1", F.GARRICK)
mock.SetUnit("party2", F.Like(F.STRANGER, { inGuild = true, visible = false }))
At(42000, "PLAYER_ENTERING_WORLD")
At(46000, "GROUP_ROSTER_UPDATE")

mock.inRaid, mock.groupSize = true, 5
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.SetUnit("raid1", F.GARRICK)
mock.SetUnit("raid2", F.SELF)
mock.SetUnit("raid3", F.STRANGER)
At(50000, "GROUP_ROSTER_UPDATE")
mock.SetUnit("raid5", F.STRANGER2)
mock.monotonic = started + 50 + mock.timers[1].delay
mock.RunTimers() -- Read the settled roster between one-second samples.
mock.SetUnit("raid4", F.PUG)
At(52000) -- The GUID resolves without another roster event.
At(54000)

mock.inRaid, mock.groupSize = false, 3
mock.SetUnit("party1", F.PUG)
mock.SetUnit("party2", F.STRANGER)
At(65000, "GROUP_ROSTER_UPDATE")
mock.groupSize = 4
mock.SetUnit("party3", F.GARRICK)
At(70000, "GROUP_ROSTER_UPDATE")
mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.SetUnit("party2", nil)
mock.SetUnit("party3", nil)
At(79000, "GROUP_ROSTER_UPDATE")
At(81000)
command("stop")

local input = table.concat(AdventurersDiaryRecorderTrace, "\n")
local trace = Trace.Parse(input)
Eq(trace.version, "SDR5", "the current recorder carries the trace's starting context")
Eq(trace.enteredWorld, false, "manual start preserves the already-settled baseline")
Check(trace.complete, "the scenario reaches a normal stop")
for _, unit in ipairs({ F.SELF, F.STRANGER, F.GARRICK, F.PUG, F.STRANGER2 }) do
    Check(not input:find(unit.guid, 1, true) and not input:find(unit.name[1], 1, true),
        "the recording contains neither the original GUID nor the original name")
end
local groups = {}
for _, frame in ipairs(trace.frames) do
    if frame.group then groups[frame.at] = frame.group end
end
Eq(groups[12000].size, 3, "the native count includes the player")
Eq(#groups[26000].members, 1, "a restricted GUID makes a partial roster")
Eq(groups[26000].size, 3, "partial read preserves the larger expected count")
Eq(groups[42000].members[1].id, 2, "the recovered member keeps the alias after changing slots")
Eq(groups[42000].members[2].visible, false, "out of range is separate from group membership")
Eq(groups[50000].members[2].id, 0, "a raid token for the player has a distinct identity")
Eq(groups[50500].members[4].id, 3, "the delayed read captures a raid member who resolved during the burst")
Eq(groups[52000].members[4].id, 4, "the ticker captures a raid member who resolved later")
Check(not groups[13000] and not groups[54000], "unchanged rosters take no extra trace rows")
local v2 = input:gsub("^SDR5", "SDR2"):gsub("(META|[^\n]+)|0|1\n", "%1\n", 1)
    :gsub("REG|[^\n]*\n", ""):gsub("(END|%d+)|manual|ok", "%1")
Eq(Trace.Parse(v2).version, "SDR2", "an older group recording is still playable")
Check(not pcall(Trace.Parse, (v2:gsub("^SDR2", "SDR1"))), "v1 cannot silently consume group snapshots")
Check(not pcall(Trace.Parse, (input:gsub("M|2|2|", "M|1|2|", 1))), "a duplicate group slot is malformed input")

T.Section("production group capture retains only supported joins and leaves")
local result = Replay.Run(trace, ".", ".", mock)
local observed = {}
for _, row in ipairs(result.groups) do
    observed[#observed + 1] = ("%d %d %s"):format(row.time - epoch, row.member, row.kind)
end
Eq(table.concat(observed, "\n"), table.concat({
    "12 1 group_join", "12 2 group_join", "50 3 group_join", "57 4 group_join",
    "65 2 group_leave", "65 3 group_leave", "70 2 group_join",
    "79 1 group_leave", "79 2 group_leave", "79 4 group_leave",
}, "\n"), "loading, a restricted member, and token reassignment cause no false join or leave")
Eq(result.groups[1].guild, true, "production preserves the guild member's join context")
Eq(result.groups[1].level, F.STRANGER.level, "production reads the companion's reported level")
Eq(result.groups[3].raid, true, "the settled scan records the first late join as a raid interaction")
Eq(result.groups[4].raid, true, "the periodic scan records the other late join as a raid interaction")
Eq(result.groups[4].map, 1436, "the raid interaction stays in the current zone")
Check(Replay.Groups(result):find("\t4\tgroup_join\t10\t1436\tyes\t\n", 1, true),
    "the report exposes retained production evidence for comparing builds")

local root = "."
local Scenario = dofile(root .. "/Dev/Replay/Scenario.lua")
local function Contains(text, phrase)
    return text:find(phrase, 1, true) ~= nil
end

T.Section("A roster can carry from the outdoor scene into a dungeon and change after it")
do
    local input = Scenario.Generate({ level = "14", zone = "Orgrimmar", seed = "61147",
        faction = "Horde", class = "WARLOCK", race = "Orc", group = "2",
        activities = "crafting,dungeon,battleground" }, root)
    local result = Replay.Run(Trace.Parse(input), root, root, T.mock)
    local main, expanded = Replay.Diary(result), Replay.Diary(result, true)
    local formed = main:find("I grouped with Marelaa.", 1, true)
    local crafted = main:find("I made Rough Sharpening Stones", 1, true)
    local joined = main:find("joined the group.", 1, true)
    local entered = main:find("I went into Ragefire Chasm.", 1, true)
    local stayed = main:find("I was still grouped with Marelaa.", 1, true)
    local match = main:find("in Warsong Gulch.", 1, true)
    Check(formed and crafted and joined and entered and stayed and match
        and formed < crafted and crafted < joined and joined < entered and entered < stayed and stayed < match,
        "company and its changes have a place in the complete reading: " .. main)
    Check(not Contains(main, "I was in a group with Marel"), "the known entry cast is not repeated")
    Check(Contains(expanded, "I was in a group with ") and Contains(expanded, "Marelda"),
        "expanded Copy keeps the entry roster: " .. expanded)
end

local function Alternate()
    local input = Scenario.Generate({ level = "23", zone = "The Barrens", seed = "61256",
        faction = "Horde", class = "HUNTER", race = "Tauren", group = "3", loot = "true",
        activities = "questing,dungeon" }, root)
    return Trace.Parse(input)
end

local function EntryFrames(trace)
    local group, entry
    for i, frame in ipairs(trace.frames) do
        if frame.kind == "G" then group = frame end
        if frame.kind == "S" and frame.state.instanceType == "party" then entry = i; break end
    end
    return assert(group), assert(entry)
end

T.Section("An alternate generated outing still reads from the quest to additions and departures")
do
    local replay = Replay.Run(Alternate(), root, root, T.mock)
    local main, expanded = Replay.Diary(replay), Replay.Diary(replay, true)
    Check(Contains(main, "I grouped with Marelaa and Marelba.")
        and Contains(main, "Marelca and Marelda joined the group.")
        and Contains(main, "Marelca and Marelda left the group. I was still grouped with Marelaa and Marelba."),
        "the narration scales with the observed batch sizes: " .. main)
    Check(Contains(expanded, "I was in a group with Marelaa, Marelba, Marelca and Marelda."),
        "expanded Copy gives the complete entry cast in stable order: " .. expanded)
    Check(not Contains(main, "we collected") and not Contains(main, "We collected"),
        "grouped questing alone supplies no shared deed")
end

T.Section("An unreadable roster breaks continuity, even if the same names return at entry")
do
    local trace = Alternate()
    local group, entry = EntryFrames(trace)
    local at = trace.frames[entry].at - 3000
    local partial = { grouped = true, raid = false, size = group.group.size, members = {} }
    for i = 1, #group.group.members - 1 do partial.members[i] = group.group.members[i] end
    table.insert(trace.frames, entry, { kind = "G", at = at, group = partial })
    table.insert(trace.frames, entry + 1, { kind = "E", at = at, event = "GROUP_ROSTER_UPDATE", n = 0, args = {} })
    table.insert(trace.frames, entry + 2, { kind = "G", at = at + 1000, group = group.group })
    local main = Replay.Diary(Replay.Run(trace, root, root, T.mock))
    Check(Contains(main, "I was in a group with Marelaa, Marelba, Marelca and Marelda."),
        "a recovered roster can still be described locally: " .. main)
    Check(not Contains(main, "joined the group.") and not Contains(main, "I was still grouped"),
        "the unreadable interval cannot promote cross-scene joins or departures: " .. main)
end

T.Section("A roster replaced at the entrance uses the local entry names")
do
    local trace = Alternate()
    local group, entry = EntryFrames(trace)
    local replacement = {}
    for key, value in pairs(group.group.members[1]) do replacement[key] = value end
    replacement.id = 5
    local nextGroup = { grouped = true, raid = false, size = group.group.size, members = { replacement } }
    for i = 2, #group.group.members do nextGroup.members[i] = group.group.members[i] end
    table.insert(trace.frames, entry, { kind = "G", at = trace.frames[entry].at, group = nextGroup })
    local main = Replay.Diary(Replay.Run(trace, root, root, T.mock))
    Check(Contains(main, "I was in a group with Marelba, Marelca, Marelda and Marelea."),
        "only the members read at entry describe the new group: " .. main)
    Check(not Contains(main, "I was still grouped"), "the later change cannot carry an unconfirmed earlier cast")
end

T.Section("A player note stays attached to the arrival it describes")
do
    local note = "I had to mend my bowstring. | Didn't expect rain."
    local function Annotate(ns)
        for guid, rows in pairs(ns.history.interactions) do
            if ns.Characters.FullName(guid) == "Marelca" then
                for _, row in ipairs(rows) do
                    if row.type == "group_join" then
                        local ref = ("party-join:%d:%s"):format(row.time, guid)
                        Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = ref, at = row.time }, note))
                        return
                    end
                end
            end
        end
        error("the fictional party arrival is missing")
    end
    local replay = Replay.Run(Alternate(), root, root, T.mock, Annotate)
    for _, expanded in ipairs({ false, true }) do
        local words = Replay.Diary(replay, expanded)
        local join = words:find("I grouped with Marelca.", 1, true)
        local written = words:find(note, 1, true)
        local entry = words:find("I went into Wailing Caverns", 1, true)
        Check(join and written and entry and join < written and written < entry,
            "Copy preserves the exact note at the observed join: " .. words)
    end
end

T.Section("An older visit keeps its local roster without any capture stamp")
do
    local function OldVisit(ns)
        for _, visit in ipairs(ns.Instances.All()) do
            visit.entryPartySince, visit.entryPartySize = nil, nil
        end
    end
    local main = Replay.Diary(Replay.Run(Alternate(), root, root, T.mock, OldVisit))
    Check(Contains(main, "I was in a group with Marelaa, Marelba, Marelca and Marelda."),
        "the old-shaped visit can still tell its own roster: " .. main)
end

T.Section("A local sighting does not turn a solo mission into a shared deed")
do
    local input = Scenario.Generate({ level = "21", zone = "The Barrens", seed = "61211",
        faction = "Horde", class = "HUNTER", race = "Orc", group = "1", activities = "questing",
        questOutcome = "complete" }, root)
    local trace = Trace.Parse(input)
    local function SeeSomeone(ns)
        local quest
        for _, record in ipairs(ns.Journey.List(ns.Journey.Mine(), "questEpisodes")) do
            if record.state == "objectivesMet" then quest = record; break end
        end
        assert(quest, "the trace must contain a finished quest objective")
        local person = T.F.STRANGER
        ns.Characters.Observe(person.guid, { first = "Alda", surname = "Reed" })
        local _, row = ns.Sightings.Record(person.guid, { source = "target" }, quest, quest.t)
        Check(row, "the local encounter is retained as a sighting")
    end
    local replay = Replay.Run(trace, root, root, T.mock, SeeSomeone)
    local main = Replay.Diary(replay)
    Check(not Contains(main, "Alda") and not Contains(main, "We ") and not Contains(main, "joined the group"),
        "the sighting supplies no quest partner: " .. main)
end

T.Section("A settled lead-in and a later draft preserve the same company sequence")
do
    local function Settle(ns)
        T.mock.fire("PLAYER_LOGOUT")
        T.mock.now = ns.Now() + ns.Sittings.GAP + 125
        ns.UI.YourDiary.BookText.Settle(T.mock.now)
        local found
        for _, edition in pairs(ns.PublishedBook.Editions(ns.ownGUID) or {}) do
            for _, part in ipairs(edition.parts) do
                for _, block in ipairs(part.blocks) do
                    if Contains(block.text, "Marelca and Marelda joined the group.") then found = true end
                end
            end
        end
        Check(found, "settlement stores the outdoor arrival before the dungeon")
    end
    local replay = Replay.Run(Alternate(), root, root, T.mock, Settle)
    local main, expanded = Replay.Diary(replay), Replay.Diary(replay, true)
    Check(Contains(main, "Marelca and Marelda joined the group.")
        and Contains(main, "I was still grouped with Marelaa and Marelba."),
        "the settled reading retains company across the boundary: " .. main)
    Check(Contains(expanded, "I was in a group with Marelaa, Marelba, Marelca and Marelda."),
        "settled prose still has the exact roster in live Details: " .. expanded)
end
