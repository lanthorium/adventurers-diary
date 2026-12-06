-- A party roster can span an outing while the companion stays out of range.
-- Run with texluajit --luaonly tests/fixtures/NearbyCompany.lua [addonRoot].
local Fixture = {}

function Fixture.Run(root, addonRoot, mock)
    local F = dofile(root .. "/tests/fixtures.lua")
    local Copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    mock.Reset()
    local start = os.time({ year = 2026, month = 11, day = 15, hour = 10 })
    local companion = F.Like(F.FRIEND, { name = { "Bram", "Ash" } })
    mock.now = start
    mock.SetUnit("player", F.Like(F.SELF, { level = 30 }))
    mock.mapNames[1444], mock.mapNames[1441] = "Feralas", "Thousand Needles"
    mock.mapNames[1412], mock.mapNames[1413] = "Mulgore", "The Barrens"
    local ns = mock.LoadAddon(addonRoot)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    ns._test.SettleGroup()
    mock.groupSize = 2
    local journey = ns.Journey.Begin(ns.ownGUID, start, 30, 1444)
    local sittings, days = {}, {}

    local distance, checked, interactionRange
    UnitDistanceSquared = function() return distance, checked end
    CheckInteractDistance = function() return interactionRange end
    local function Pulse(at, mapID, yards, visible, fallback)
        mock.now, mock.mapID, mock.zone = at, mapID, mock.mapNames[mapID]
        mock.position = { x = 0.4, y = 0.5 }
        mock.SetUnit("party1", F.Like(companion, { visible = visible }))
        distance, checked, interactionRange = yards and yards ^ 2, yards ~= nil, fallback
        ns._test.TogetherTick()
    end

    for i, case in ipairs({
        { label = "Nearby only in Feralas", maps = { 1444, 1441 }, left = 20, right = 90, fallback = true },
        { label = "Nearby in both zones", maps = { 1412, 1413 }, left = 20, fallback = true },
        { label = "Grouped with neither zone confirmed", maps = { 1444, 1441 } },
    }) do
        local from = start + (i - 1) * 86400
        local first, second = unpack(case.maps)
        sittings[i] = { from = from, to = from + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        for n, mapID in ipairs(case.maps) do
            journey.segments[#journey.segments + 1] = { kind = "stop", from = from + 300 * (n - 1), to = from + n * 300,
                mapID = mapID, x = 0.4, y = 0.5, seconds = 300, levelFrom = 30, levelTo = 30 }
        end
        mock.now, mock.mapID = from, first
        mock.SetUnit("party1", F.Like(companion, { visible = false }))
        ns.Group.Scan()
        assert(ns.Diary.Add(companion.guid, { source = "keybind", quiet = true }) or ns.Diary.IsDiary(companion.guid))
        ns._test.TogetherTick()
        for offset = 60, 270, 30 do Pulse(from + offset, first, case.left, i ~= 3) end
        for offset = 330, 540, 30 do Pulse(from + offset, second, case.right, true, case.fallback) end
        local session = assert(ns.Sessions.Current())
        ns.Sessions.Close(session, from + 600)
        local participant = assert(session.participants[companion.guid])
        days[i] = { at = from + 100, label = case.label, samples = participant.nearbyZones or {}, legacy = participant.near }
    end
    journey.sittings = ns.Sittings.Lines(sittings)
    mock.now = sittings[#sittings].to + 120
    ns.Journey.Touch()
    for _, day in ipairs(days) do
        day.main = Copy(ns, day.at, false)
        day.expanded = Copy(ns, day.at, true)
    end
    local comparable = days[2]
    if comparable.samples[2] then
        mock.now = mock.now + ns.Sittings.GAP + 120
        ns.UI.YourDiary.BookText.Settle(mock.now)
        local diary = ns.UI.YourDiary
        local _, page = Copy(ns, comparable.at, false)
        local outing = page.recap.entries[page.open].outings[page.piece]
        local edition = assert(ns.PublishedBook.Get(ns.ownGUID, ns.JourneyDays.OutingRef(outing)))
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                if block.text:find("and later in The Barrens", 1, true) then comparable.settled = block.text end
            end
        end
        -- Retract the second observation from the fictional evidence, then
        -- let the normal reader repair and regenerate the settled passage.
        local secondSighting = table.remove(comparable.samples, 2)
        ns.Touch()
        ns.Journey.Touch()
        comparable.repaired, page = Copy(ns, comparable.at, false)
        local proposal = assert(diary.BookRewritePreview(page, page.recap.entries[page.open]))
        assert(diary.BookRewriteAccept(proposal))
        comparable.rewritten = Copy(ns, comparable.at, true)
        comparable.samples[2] = secondSighting
    end
    return days
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])NearbyCompany%.lua$")
if here then
    local root = here .. "../.."
    local mock = dofile(root .. "/tests/wowmock.lua")
    for _, day in ipairs(Fixture.Run(root, arg[1] or root, mock)) do
        print("## " .. day.label .. "\n\n" .. day.main .. "\n\n### Expanded Copy\n\n" .. day.expanded)
        print("\n### Nearby observations")
        for _, sample in ipairs(day.samples) do
            print(sample.mapID, sample.first - day.at + 100, sample.last - day.at + 100)
        end
        if day.settled then
            print("\n### Settled passage\n\n" .. day.settled .. "\n\n### Repaired Copy\n\n" .. day.repaired
                .. "\n\n### Regenerated expanded Copy\n\n" .. day.rewritten)
        end
        print("")
    end
end

return Fixture
