-- Fictional campsite outings through aura and roster capture and the diary's Copy action.
local CampfireCopy = {}

function CampfireCopy.Run(root, mock, variant, addonRoot, settle)
    mock.Reset()
    local F = dofile(root .. "/tests/fixtures.lua")
    local copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local second = variant == "second" or variant == "soloBag"
    local bagOnly = variant == "soloBag" or variant == "bagRegroup"
    local midnight = variant == "midnight"
    local start = os.time({ year = 2026, month = 11, day = second and 28 or 27,
        hour = midnight and 23 or 14, min = midnight and 56 or 0 })
    local function At(offset)
        mock.now, mock.monotonic = start + offset, 3600 + offset
    end
    At(0)
    mock.zone, mock.subZone = second and "Westfall" or "Mulgore", second and "Sentinel Hill" or "Red Rocks"
    mock.mapID = second and 1436 or 1412
    mock.mapNames[mock.mapID] = mock.zone
    mock.position = { x = 0.51, y = 0.53 }
    mock.world = { x = -3100, y = -1100, inst = 0 }
    mock.SetUnit("player", F.Like(F.SELF, { level = 12 }))
    local companion = second and F.STRANGER2 or F.STRANGER
    local auras = {}
    C_UnitAuras = {
        GetAuraDataByIndex = function(unit, i) return (auras[unit] or {})[i] end,
        GetPlayerAuraBySpellID = function(id)
            for _, aura in ipairs(auras.player or {}) do if aura.spellId == id then return aura end end
        end,
    }
    CheckInteractDistance = function(unit, distance)
        return unit == "nameplate1" and distance == 3 and variant ~= "distant"
    end
    local ns = mock.LoadAddon(addonRoot or root)
    local errors = {}
    geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.RunTimers()
    local journey = ns.Journey.Begin(ns.ownGUID, start, 12, mock.mapID)
    ns.Sittings.Note(journey, start)
    ns.Fire("SD_WORLD_SETTLED")

    local function Group(offset, member)
        At(offset)
        mock.SetUnit("party1", member)
        mock.groupSize = member and 2 or 0
        mock.fire("GROUP_ROSTER_UPDATE")
    end
    if variant ~= "soloBag" then
        Group(15, companion)
        if variant == "original" then assert(ns.Diary.Add(companion.guid, { quiet = true })) end
        Group(39, nil)
        mock.SetUnit("nameplate1", companion)
    end
    At(45)
    local fire = { spellId = 1229739, auraInstanceID = 101, expirationTime = GetTime() + 60 }
    local bag = { spellId = 1331671, auraInstanceID = 102, expirationTime = 0 }
    auras.player = bagOnly and { bag } or variant == "second" and { fire } or { fire, bag }
    auras.nameplate1 = not bagOnly and { fire } or nil
    mock.fire("UNIT_AURA", "player", { addedAuras = auras.player })
    for offset = 50, 105, 5 do
        At(offset)
        ns.Campfire.Sweep()
    end
    local removed = {}
    for _, aura in ipairs(auras.player) do removed[#removed + 1] = aura.auraInstanceID end
    auras.player = {}
    mock.fire("UNIT_AURA", "player", { removedAuraInstanceIDs = removed })
    mock.SetUnit("nameplate1", nil)

    if variant ~= "soloBag" then
        if variant == "interrupted" then
            At(195)
            ns.Journey.Level(journey, 13, mock.now, ns.Where())
        end
        Group(variant == "late" and 706 or variant == "second" and 705 or 300, companion)
    end
    if variant == "second" then
        At(732)
        ns.SharedTravel.Save(journey, "follow", mock.now,
            { [companion.guid] = { firstAt = start + 708, lastAt = mock.now } })
    end
    At(750)
    if variant == "original" then ns.Journey.Level(journey, 13, mock.now, ns.Where()) end
    journey.segments = { { kind = "stop", from = start, to = mock.now, seconds = 750,
        mapID = mock.mapID, subZone = mock.subZone, x = 0.51, y = 0.53, r = 20,
        levelFrom = 12, levelTo = (variant == "original" or variant == "interrupted") and 13 or 12,
        diaryRecordID = ns.NewJourneyID() } }
    journey.sittings = ns.Sittings.Lines({ { from = start, to = mock.now } })
    At(760)
    ns.Journey.Touch()
    local main = copy(ns, start, false)
    local details = copy(ns, start, true)
    local result = { main = main, details = details, fire = ns.Campfire.List(journey)[1],
        companion = ns.Journey.List(journey, "campfireCompanions")[1], rows = ns.Interactions.For(companion.guid) }
    if settle then
        mock.now = mock.now + ns.Sittings.GAP + 160
        local diary = ns.UI.YourDiary
        diary.BookText.Settle(mock.now)
        local settled, page = copy(ns, start, false)
        result.settled = settled
        local entry = page.recap.entries[page.open]
        local edition = ns.PublishedBook.Get(ns.ownGUID, ns.JourneyDays.OutingRef(entry.outings[page.piece]))
        for _, part in ipairs(edition and edition.parts or {}) do
            for _, block in ipairs(part.blocks) do
                for _, claim in ipairs(block.claims or {}) do
                    if claim.predicate == "party.regrouped" then result.regroupClaim = claim end
                end
            end
        end
        local proposal = diary.BookRewritePreview(page, entry)
        if proposal then
            assert(diary.BookRewriteAccept(proposal))
            result.rewritten = copy(ns, start, false)
        end
        local join = result.rows[#result.rows]
        if join and join.diaryRecordID and join.type == "group_join" then
            join.time = start + 755
            ns.TouchSeen()
            result.repaired = copy(ns, start, false)
        end
    end
    assert(#errors == 0, errors[1])
    return result
end

if arg[0]:match("CampfireCopy%.lua$") then
    local root = assert(arg[0]:match("^(.*)tests[/\\]fixtures[/\\]CampfireCopy%.lua$")) .. "."
    local mock = dofile(root .. "/tests/wowmock.lua")
    for _, variant in ipairs({ "original", "second", "interrupted", "late", "distant", "soloBag", "bagRegroup", "midnight" }) do
        local run = CampfireCopy.Run(root, mock, variant, arg[1], variant == "original")
        print("--- " .. variant .. " ---\n" .. run.main .. "\n\n--- Expanded Copy ---\n" .. run.details)
        if run.settled then print("\n--- Settled Copy ---\n" .. run.settled) end
        if run.rewritten then print("\n--- Rewritten Copy ---\n" .. run.rewritten) end
        if run.repaired then print("\n--- Repaired Copy ---\n" .. run.repaired) end
    end
end

return CampfireCopy
