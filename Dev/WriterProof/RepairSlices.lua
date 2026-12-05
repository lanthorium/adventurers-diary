-- Fictional dated replay through the saved edition, evidence correction and Copy.
-- luajit Dev/WriterProof/RepairSlices.lua [addonRoot]
local Proof = {}

local function Read(root, addon, mock)
    mock.Reset()
    local fixture = dofile(root .. "/tests/fixtures.lua")
    local ns = mock.LoadAddon(addon)
    mock.SetUnit("player", fixture.SELF)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen = true
    mock.fire("PLAYER_LOGIN")
    ns.SetSetting("keepRoute", true)
    local diary, owner = ns.UI.YourDiary, ns.ownGUID
    local book, days = ns.PublishedBook, ns.JourneyDays
    local reading = diary.BookText
    local copy = dofile(root .. "/tests/fixtures/WetlandsCopy.lua").Copy
    local start = ns.DayStart(book.StartedAt()) + 34 * 3600
    local cut, finish = start + 180, start + 360
    local journey = ns.Journey.Begin(owner, start, 20, 1436)
    journey.sittings = ns.Sittings.Lines({ { from = start, to = finish,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() } })
    journey.segments = { { kind = "stop", from = start, to = finish, seconds = finish - start,
        mapID = 1436, subZone = "Sentinel Hill", x = .56, y = .47, r = 20, levelFrom = 20, levelTo = 20 } }

    local function Chapter()
        ns.Journey.Touch()
        local _, page = copy(ns, start + 1, false)
        local chapter = diary.OpenPieceOf(page.recap.entries[page.open])
        return page.ctx, chapter, days.OutingRef(chapter)
    end

    local function Seal(key, chapter, block)
        local earlier = { from = chapter.from, to = cut, blocks = {} }
        local later = { from = cut, to = chapter.to, blocks = block and { block } or {} }
        assert(book.Write(owner, key, { title = "Sentinel Hill", through = chapter.to, parts = { earlier, later } }))
        return earlier, later
    end

    local function Block(record, at, words, descriptions)
        local ref = assert(ns.History.RefFor(owner, record))
        local block = { at = at, key = "story", text = words, support = book.Dependencies(owner, { ref }),
            people = {}, stories = {} }
        if descriptions then
            block.claims, block.claimsComplete = book.Claims(owner, words, descriptions, block.support,
                function(source) return ns.History.RefFor(owner, source) end, nil, finish + 1)
            assert(block.claimsComplete, "the archived result must have a complete claim")
        end
        return block
    end

    local function Match()
        local text = ns.UI.JourneyText
        local match = ns.Matches.New({ me = owner, map = 489, startedAt = start, t0 = 0, faction = 0, state = "noboard" })
        local endAt = start + 300
        mock.now = endAt
        ns.Matches.Complete(match, 1, 300, endAt)
        local words, _, claims = text.MatchTurningPoint(match)
        local foe = ns.Matches.Ref(match, "Vela Ford", owner)
        ns.Matches.Flag(match, start + 35, "p", 0, foe)
        ns.Matches.Flag(match, start + 75, "r", 0, "0")
        ns.History.RecordRevision(owner, match, "matches")
        local obsolete = Block(match, endAt, words, claims)

        mock.now = finish + 30
        local ctx, chapter, key = Chapter()
        local early = Seal(key, chapter, obsolete)
        reading.ApplyChoice(chapter, early, ctx)
        local old = assert(book.Get(owner, key))
        assert(book.Write(owner, key, { title = old.title, through = cut, parts = { old.parts[1] } }))
        local continuation = copy(ns, start + 1, false)
        assert(book.Write(owner, key, old))
        local before = copy(ns, start + 1, false)
        old = book.Get(owner, key)
        ns.Matches.Complete(match, 0, 300, endAt)
        local after = copy(ns, start + 1, false)
        local repaired = book.Get(owner, key)
        return { before = before, after = after, continuation = continuation,
            early = repaired.parts[1], priorEarly = old.parts[1],
            late = repaired.parts[2], cut = cut, finished = endAt }
    end

    local function Loot(exactLink, ambiguous)
        local text = ns.UI.JourneyText
        local early = { guid = owner, itemID = 5187, item = "|Hitem:5187|h[Warden's Hammer]|h", time = start + 70 }
        local later = { guid = owner, itemID = 5194, item = "|Hitem:5194|h[Weathered Axe]|h", time = start + 220 }
        mock.now = finish
        local visit = ns.Instances.New({ me = owner, instanceID = 36, instanceType = "party", name = "The Deadmines",
            startedAt = start, endedAt = finish, spans = { { from = start, to = finish } }, loot = { early, later } })
        if ambiguous then
            visit.loot[3] = { guid = owner, itemID = later.itemID,
                item = "|Hitem:5194|h[Another Axe]|h", time = later.time }
        end
        ns.History.RecordRevision(owner, visit, "visits")
        mock.now = finish + 30
        local ctx, chapter, key = Chapter()
        Seal(key, chapter)
        local expanded, page = copy(ns, start + 1, true)
        local detail = {}
        for _, row in ipairs(page.items) do
            if row.expandedDetail and row.readAt and row.detailAt then
                detail[row.detailAt] = { from = row.readAt, words = diary.PlainOutingText(row.text) }
            end
        end
        local options = text.RunLootDetails(visit, chapter)
        local laterOption = options[2]
        local passage
        for _, phase in ipairs(days.Passages(chapter, journey, ctx)) do
            if phase.from <= later.time and later.time < phase.to then passage = phase.passageRef; break end
        end
        assert(ns.StoryChapters.Set(owner, key, "select", laterOption.id, passage))
        if exactLink then
            laterOption.claims[1].sources = { { record = visit, collection = "loot",
                match = { guid = owner, time = later.time, item = later.item }, fields = { "itemID" } } }
        end
        local older = Block(visit, later.time, laterOption.text, laterOption.claims)
        local prefix = Seal(key, chapter, older)
        local before = copy(ns, start + 1, true)
        if ambiguous then visit.loot[3] = nil end
        later.item = "|Hitem:5194|h[Taskmaster Axe]|h"
        ns.History.RecordRevision(owner, visit, "visits")
        local after = copy(ns, start + 1, true)
        local repaired = book.Get(owner, key)
        return { before = before, after = after, expanded = expanded, details = detail, cut = cut,
            earlierAt = early.time, laterAt = later.time,
            early = repaired.parts[1], priorEarly = prefix, late = repaired.parts[2] }
    end

    return { Match = Match, Loot = Loot }
end

function Proof.Run(root, mock, addon)
    mock = mock or dofile(root .. "/tests/wowmock.lua")
    local match = Read(root, addon or root, mock).Match()
    local loot = Read(root, addon or root, mock).Loot()
    local oldLoot = Read(root, addon or root, mock).Loot(true)
    local ambiguousLoot = Read(root, addon or root, mock).Loot(true, true)
    mock.Reset()
    return { match = match, loot = loot, oldLoot = oldLoot, ambiguousLoot = ambiguousLoot }
end

local script = arg and arg[0] and arg[0]:gsub("\\", "/")
local here = script and script:match("^(.*[/])RepairSlices%.lua$")
if here then
    local result = Proof.Run(here .. "../..", nil, arg[1])
    io.write("## Match before repair\n\n", result.match.before, "\n\n",
        "## Match after repair\n\n", result.match.after, "\n\n",
        "## Match with a sealed prefix and a live continuation\n\n", result.match.continuation, "\n\n",
        "## Run receipt Details by slice\n\n", result.loot.expanded, "\n\n",
        "## Run before repair\n\n", result.loot.before, "\n\n",
        "## Run after repair\n\n", result.loot.after, "\n")
end

return Proof
