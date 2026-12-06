-- Fictional arrival, quest hunt, and closing work through the dated Copy.
local Scene = {}

function Scene.Read(root, mock, variant, addonRoot)
    mock.Reset()
    local F = dofile(root .. "/tests/fixtures.lua")
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local start = os.time({ year = 2026, month = 11, day = 25, hour = 14 })
    local from, city = 1437, (variant == "second" or variant == "hand-ins-second") and 1453 or 1455
    local cityName = city == 1453 and "Stormwind City" or "Ironforge"
    mock.now, mock.mapID, mock.zone = start, from, "Wetlands"
    mock.mapNames[from], mock.mapNames[city] = "Wetlands", cityName
    mock.SetUnit("player", F.SELF)
    local ns = mock.LoadAddon(addonRoot or root)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    local owner = ns.ownGUID
    local route = ns.Journey.Begin(owner, start, 25, from)
    local finish = start + 1010
    route.sittings = ns.Sittings.Lines({ { from = start, to = finish,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
    route.segments = {
        { kind = "stop", from = start, to = start + 300, mapID = from, levelFrom = 25, levelTo = 25 },
        { kind = variant == "sparse" and "road" or "flight", from = start + 300, to = start + 370,
            mapID = from, mapID1 = from, mapID2 = city, levelFrom = 25, levelTo = 25 },
        { kind = "stop", from = start + 370, to = finish, mapID = city, levelFrom = 25, levelTo = 25 },
    }
    for _, segment in ipairs(route.segments) do segment.diaryRecordID = ns.NewJourneyID() end
    local quarry = variant == "quarry-names" and {
        [7003] = { n = 8, name = "River Watch Man" }, [7004] = { n = 4, name = "Mire Subchief" },
        [7006] = { n = 2, name = "Marsh Deer" },
    } or { [7003] = { n = 10, name = "River Stalker" }, [7004] = { n = 4, name = "Mire Stalker" } }
    local hunt = ns.Journey.Append(route, "hunts", { t = start + 150, need = 1, kills = 14,
        partial = variant == "sparse", displayVerified = true, item = "River Stalker Fang", itemID = 7001,
        title = "A Bounty for the Crossing", questID = 7002, name = quarry[7003].name, npcID = 7003,
        byKind = quarry,
        expected = 1 }, { mapID = from })
    if variant:find("^hand%-ins") then
        local function Quest(at, id, cycle, state, title, map, acceptedAt)
            ns.Journey.Append(route, "questEpisodes", { t = start + at, questID = id,
                cycle = cycle, state = state, title = title, acceptedAt = acceptedAt }, { mapID = map })
        end
        Quest(150, hunt.questID, 31, "objectivesMet", hunt.title, from)
        Quest(225, hunt.questID, variant == "hand-ins-unrelated" and 32 or 31, "turnedIn", hunt.title, from)
        Quest(-ns.DAY, 7005, 33, "accepted", "A Letter for the Archivist", from)
        Quest(395, 7005, 33, "turnedIn", "A Letter for the Archivist",
            variant == "hand-ins-unrelated" and from or city, start - ns.DAY)
        local witness = "Player-0-EDC7"
        ns.Characters.Observe(witness, { first = "Mira", surname = "Reed" })
        ns.Sessions.New({ startedAt = start, endedAt = finish, questTurnIns = {
            { t = start + 395, questID = 7005, participants = { [witness] = "nearby" } },
        } })
    end
    local function Work(at, kind, id, name, extra)
        local record = { t = start + at, kind = kind, recipeID = id, subZone = kind == "learn" and "Cooks' Hall" or cityName,
            zone = cityName, skillLine = 185, name = name }
        for key, value in pairs(extra or {}) do record[key] = value end
        ns.Journey.Append(route, "workmanship", record, { mapID = city })
    end
    Work(420, "learn", 8101, "Herbed Trout")
    Work(432, "learn", 8102, "Roast Quail")
    Work(570, "craft", 8103, "Honey Cake", { itemID = 8201, quantity = 5, first = true })
    Work(700, "craft", 8103, "Honey Cake", { itemID = 8201, quantity = 4, explicitBatch = true, crafts = 4 })
    Work(940, "craft", 8104, "Spiced Catfish", { itemID = 8202, quantity = 3, first = true })
    if variant == "hand-ins-interrupted" then
        route.levels[26] = { at = start + 190, mapID = from, diaryRecordID = ns.NewJourneyID() }
    elseif variant == "interrupted" then
        route.levels[26] = { at = start + 650, mapID = city, diaryRecordID = ns.NewJourneyID() }
    end
    mock.now = finish + ns.Sittings.GAP + 121
    ns.Journey.Touch()
    local draft = Copy(ns, start, false)
    ns.UI.YourDiary.BookText.Settle(mock.now)
    local main = Copy(ns, start, false)
    local details, page = Copy(ns, start, true)
    return { draft = draft, main = main, details = details, hunt = hunt,
        refs = route.workmanship, page = page, ns = ns, route = route, start = start }
end

if ... == nil or ... == "--report" then
    local root = "."
    local mock = dofile(root .. "/tests/wowmock.lua")
    for _, variant in ipairs({ "complete", "second", "sparse", "interrupted", "hand-ins", "hand-ins-second",
        "hand-ins-unrelated", "hand-ins-interrupted", "quarry-names" }) do
        local result = Scene.Read(root, mock, variant, arg[2])
        io.write("## ", variant, "\n\n", result.main, "\n\n", result.details, "\n\n")
    end
end

return Scene
