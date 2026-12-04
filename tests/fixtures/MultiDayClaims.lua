-- Replay a complete fictional month through production publication and Copy.
-- Usage: luajit tests/fixtures/MultiDayClaims.lua [source root] [addon root]
local root = arg[1] or "."
local addonRoot = arg[2] or root
local mock = dofile(root .. "/tests/wowmock.lua")
local F = dofile(root .. "/tests/fixtures.lua")
local fixture = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
local TITLE, CORRECTED = "The Westfall Dispatch", "The Sentinel Hill Dispatch"
local NOTE = "I folded this note into the page. | Leave it as written."
local days, route, owner, ns = {}, nil, F.SELF.guid, nil

local function Clone(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for key, field in pairs(value) do out[key] = Clone(field) end
    return out
end

local function Clock(day, seconds)
    return os.time({ year = 2026, month = 11, day = day, hour = 14, min = 0, sec = 0 }) + (seconds or 0)
end

local errors = {}
local function Boot(now, account, character)
    mock.Reset()
    mock.now = now
    AdventurersDiaryDB, AdventurersDiaryCharDB = account, character
    mock.SetUnit("player", F.Like(F.SELF, { level = 18, faction = { "Alliance", "Alliance" } }))
    mock.mapNames[1436], mock.mapNames[1437], mock.mapNames[291] = "Westfall", "Wetlands", "The Deadmines"
    mock.mapID, mock.zone, mock.subZone = 1436, "Westfall", "Sentinel Hill"
    geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    ns = mock.LoadAddon(addonRoot)
    mock.fire("ADDON_LOADED", ns.addonName)
    ns.db.settings.introSeen, ns.db.settings.keepRoute = true, true
    mock.fire("PLAYER_LOGIN")
    assert(not ns.dbReadOnly and ns.ownGUID == owner, "the replay cannot open the diary owner")
end

local function At(time, where)
    mock.now, mock.monotonic = time, time - Clock(1) + 3600
    mock.mapID, mock.zone, mock.subZone = where.mapID, where.zone, where.subZone
    mock.position = { x = where.x, y = where.y }
end

local function Stop(at, finish, where)
    local segment = { kind = "stop", from = at, to = finish, seconds = finish - at, levelFrom = 18, levelTo = 18,
        mapID = where.mapID, subZone = where.subZone, x = where.x, y = where.y, r = 20,
        diaryRecordID = ns.NewJourneyID() }
    route.segments[#route.segments + 1] = segment
    ns.Journey.RecordRevision(route, segment, "route")
    return segment
end

local function Camp(day)
    return ns.Campfire.Add(route, day.at + 100, day.where)
end

local function Quest(day, title, id)
    local t = day.at
    ns.Journey.Append(route, "questEpisodes", { t = t + 40, kind = "accepted", state = "accepted", cycle = 1,
        questID = id, title = title, subZone = day.where.subZone }, day.where)
    ns.Journey.Append(route, "questEpisodes", { t = t + 180, kind = "objectivesMet", state = "objectivesMet", cycle = 1,
        questID = id, title = title, subZone = day.where.subZone }, day.where)
    return ns.Journey.Append(route, "finales", { t = t + 360, title = title, questID = id, n = 2,
        level = 18, subZone = day.where.subZone }, day.where)
end

local function Dungeon(day)
    local t = day.at
    mock.groupSize = 3
    mock.SetUnit("party1", F.Like(F.GARRICK, { level = 18 }))
    mock.SetUnit("party2", F.Like(F.FRIEND, { level = 18 }))
    mock.fire("GROUP_ROSTER_UPDATE")
    local inside = { mapID = 291, zone = "The Deadmines", subZone = "", x = 0.53, y = 0.51 }
    At(t + 60, inside)
    mock.inInstance, mock.instanceName, mock.instanceID = true, "The Deadmines", 36
    mock.fire("ZONE_CHANGED_NEW_AREA")
    local visit = assert(ns.Instances.Current(), "instance visit was not captured")
    At(t + 190, inside)
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.fire("ENCOUNTER_START", 2741, "Rhahk'Zor", 1, 3)
    At(t + 225, inside)
    mock.fire("PLAYER_DEAD")
    At(t + 230, inside)
    mock.fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 3, 0)
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    At(t + 275, inside)
    mock.fire("PLAYER_ALIVE")
    At(t + 355, inside)
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.fire("ENCOUNTER_START", 2741, "Rhahk'Zor", 1, 3)
    At(t + 405, inside)
    mock.fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 3, 1)
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    At(t + 540, day.where)
    mock.inInstance = false
    mock.fire("ZONE_CHANGED_NEW_AREA")
    ns.Instances.Close(mock.now)
    mock.groupSize = 0
    mock.SetUnit("party1", nil)
    mock.SetUnit("party2", nil)
    mock.fire("GROUP_ROSTER_UPDATE")
    assert(#visit.pulls == 2 and visit.deathLog[1].pull == 1, "fixture did not retain two attempts and the linked death")
    local segment = Stop(t + 60, day.finish, day.where)
    segment.kind, segment.name, segment.instanceID, segment.instanceType = "dungeon", "The Deadmines", 36, "party"
    ns.Journey.RecordRevision(route, segment, "route")
end

local function Trade(day, serial)
    local link, who = "|Hitem:4496|h[Small Brown Pouch]|h", F.STRANGER.guid
    local copy = "Item-1-0-" .. serial
    ns.Workmanship.Add(route, { kind = "craft", t = day.at + 175, itemID = 4496, name = "Small Brown Pouch",
        link = link, quantity = 1, itemGUID = copy, profession = "Tailoring" }, day.where)
    local trade = ns.Interactions.Add(who, "trade", { time = day.at + 470, where = day.where,
        context = { tradeId = serial, given = { { name = "Small Brown Pouch", link = link,
            count = 1, slot = 1, itemGUID = copy } } } })
    ns.Workmanship.Transfer(route, copy, who, trade, 1)
    return trade
end

local function Capture()
    Boot(Clock(1))
    route = assert(ns.Journey.Begin(owner, Clock(1), 18, 1436))
    ns.Characters.Observe(F.STRANGER.guid, { first = "Mira", surname = "Reed" })
    ns.Diary.Add(F.STRANGER.guid, { quiet = true })
    ns.Characters.Observe(F.GARRICK.guid, { first = "Garrick", surname = "Fallow" })
    ns.Diary.Add(F.GARRICK.guid, { quiet = true })
    local sittings, quest, trade = {}, nil, nil
    for i = 1, 30 do
        local at = Clock(i)
        local west = i % 2 == 1
        local where = { mapID = west and 1436 or 1437, zone = west and "Westfall" or "Wetlands",
            subZone = west and "Sentinel Hill" or "Bluegill Marsh", x = 0.53, y = 0.51 }
        local sitting = { from = at, to = at + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
        local day = { at = at, finish = sitting.to, where = where, key = ("e:%.0f"):format(sitting.entryID) }
        days[i], sittings[i] = day, sitting
        At(at, where)
        if i == 4 or i == 14 or i == 24 then
            Stop(at, at + 60, where)
            Dungeon(day)
        else
            Stop(at, day.finish, where)
            if i % 5 == 2 then
                local titles = { [2] = "A Letter from the Marsh", [7] = TITLE, [12] = "A Broken Seal",
                    [17] = "Supplies for the Tower", [22] = "A Message Upstream", [27] = "The Last Satchel" }
                local finale = Quest(day, titles[i], 92000 + i)
                if i == 7 then quest = finale end
            elseif i % 5 == 3 or i == 19 then
                local receipt = Trade(day, 1200 + i)
                if i == 19 then trade = receipt end
            elseif i % 5 == 1 then
                ns.Journey.Append(route, "duels", { t = at + 105, ended = at + 120,
                    guid = F.GARRICK.guid, lost = 1, last = "lost" }, where)
                ns.Journey.Append(route, "duels", { t = at + 185, ended = at + 205,
                    guid = F.GARRICK.guid, won = 1, last = "won" }, where)
            end
            Camp(day)
        end
    end
    route.sittings = ns.Sittings.Lines(sittings)
    ns.Journey.Touch()
    mock.now = Clock(30, 600 + ns.Sittings.GAP + 180)
    local index = ns.JourneyDays.Build(route, ns.JourneyRecap.Context(owner, mock.now))
    local entry, k = ns.JourneyDays.OutingAt(index, days[7].at)
    assert(entry and ns.JourneyDays.OutingRef(entry.outings[k]) == days[7].key,
        "the correction day's authored anchor must be exact")
    assert(ns.JournalMemories.SetOutingNote(owner, entry.day, days[7].at, NOTE, days[7].key))
    ns.UI.YourDiary.BookText.Settle(mock.now)
    for _, day in ipairs(days) do
        local dayEntry, position = ns.JourneyDays.OutingAt(index, day.at)
        day.key = assert(ns.JourneyDays.OutingRef(dayEntry and dayEntry.outings[position]), "a fixture date lost its outing")
    end
    return quest, trade
end

local function IsDetailDateHeading(row)
    return row.expandedDetail and not row.action and not row.readBlock and not row.note
        and row.readKey and row.readKey:match("^detail%-date:%d+$")
end

local function Copy(day, expanded)
    local ok, text, page = pcall(fixture.Copy, ns, day.at, expanded)
    assert(ok, date("%Y-%m-%d", day.at) .. (expanded and " expanded: " or " main: ") .. tostring(text))
    local entry = page.recap.entries[page.open]
    assert(ns.JourneyDays.OutingRef(entry.outings[page.piece]) == day.key, "Copy opened a different outing")
    local rendered = {}
    local detailsStarted, pendingDate
    for _, row in ipairs(page.items) do
        if IsDetailDateHeading(row) then
            pendingDate = ns.UI.YourDiary.PlainOutingText(row.text)
        elseif row.note or row.readBlock and not row.action or row.publishedHeading then
            if row.expandedDetail then
                if not detailsStarted then rendered[#rendered + 1] = ns.L["Details"] end
                detailsStarted = true
                if pendingDate then rendered[#rendered + 1] = pendingDate end
                pendingDate = nil
            end
            rendered[#rendered + 1] = ns.UI.YourDiary.PlainOutingText(row.text)
        end
    end
    assert(text:match("^.-\n\n(.*)$") == table.concat(rendered, "\n\n"), "Copy differs from reader rows")
    return text, page
end

local function ReadBook()
    local book = {}
    for i, day in ipairs(days) do
        assert(ns.PublishedBook.Get(owner, day.key), "unpublished day " .. i)
        local main, page = Copy(day, false)
        local expanded, details
        for _, item in ipairs(page.items) do
            if item.chapterKey == "outing-details" then
                expanded, page = Copy(day, true)
                details = {}
                for _, row in ipairs(page.items) do
                    if row.expandedDetail and not row.action and not IsDetailDateHeading(row) then
                        local evidence = row.detailEvidence
                        assert(evidence and evidence.claimsComplete and evidence.claims and #evidence.claims > 0,
                            ("day %d Details line has incomplete typed evidence: %s"):format(i, row.text))
                        local plain = ns.UI.YourDiary.PlainOutingText
                        assert(plain(evidence.text) == plain(row.text), "claim evidence belongs to a different Details line")
                        details[#details + 1] = { evidence = evidence, copied = not not row.readBlock }
                    end
                end
                for _, open in ipairs(page.items) do
                    if open.chapterKey == "outing-details" then open.action(); break end
                end
                break
            end
        end
        assert(expanded, "missing expanded reading on day " .. i)
        book[i] = { main = main, expanded = expanded, details = details }
    end
    -- Pin a real exported row independently of the reader's eligibility flags.
    assert(book[2].expanded:find("\n\nDetails\n\n2 November\n\nI spent ten minutes at Bluegill Marsh.\n\n", 1, true),
        "the first dated stop is missing from expanded Copy")
    return book
end

local function Historical(ref, token)
    return ns.History.ResolveAt(owner, ref, token)
end

local function SameDay(a, b) return a.main == b.main and a.expanded == b.expanded end
local quest, trade = Capture()
local original = ReadBook()
local questRef, tradeRef = assert(ns.History.Ref(quest, "finales")), assert(ns.History.Ref(trade, "interactions"))
local leg = assert(ns.History.TradeLineRef(trade, "given", 1))
local old = assert(ns.History.Query(owner).revision, "the owner has no durable knowledge checkpoint")
assert(Historical(questRef, old).record.title == TITLE)
assert(Historical(leg, old), "the accepted outgoing leg was missing from its checkpoint")
assert(original[7].main:find(TITLE, 1, true) and original[7].main:find(NOTE, 1, true), "the baseline missed the corrected title or note")
assert(original[19].main:find("Mira Reed", 1, true), "the baseline did not print the authorized trade")

-- The replay injects a corrected earlier fact through the same revision
-- entry point used by validated capture updates. Its outing time stays put.
local _, _, openCopy = fixture.Copy(ns, days[7].at, false)
assert(openCopy.text:find(TITLE, 1, true), "the correction test must start with a visible stale claim")
quest.title = CORRECTED
ns.Journey.RecordRevision(route, quest, "finales")
assert(openCopy.text == "", "the committed correction left old wording in an already open Copy field")
for _, episode in ipairs(ns.Journey.List(route, "questEpisodes")) do
    if episode.questID == quest.questID then
        episode.title = CORRECTED
        ns.Journey.RecordRevision(route, episode, "questEpisodes")
    end
end
ns.Journey.Touch()
local corrected = ReadBook()
assert(corrected[7].main:find(CORRECTED, 1, true) and corrected[7].main:find(NOTE, 1, true), corrected[7].main)
assert(not corrected[7].expanded:find(TITLE, 1, true) and corrected[7].expanded:find(CORRECTED, 1, true), corrected[7].expanded)
assert(not corrected[7].main:find(TITLE, 1, true), corrected[7].main)
for i = 1, 30 do if i ~= 7 then assert(SameDay(original[i], corrected[i]), "correction changed day " .. i) end end
assert(Historical(questRef, old).record.title == TITLE, "correction changed the earlier observation")

-- A distinctly identified fact arrives late for day 11. Earlier knowledge
-- cannot see it, even though its effective time belongs to that day.
local late = ns.Journey.Append(route, "tames", { t = days[11].at + 410, npcID = 1002,
    beast = "A hill fox", subZone = days[11].where.subZone }, days[11].where)
local lateRef = assert(ns.History.Ref(late, "tames"))
assert(not Historical(lateRef, old) and ns.History.Resolve(owner, lateRef))
local afterLate = ReadBook()
for i = 1, 30 do
    assert(SameDay(afterLate[i], corrected[i]), "later enrichment changed Copy on day " .. i)
end

assert(ns.Interactions.Remove(F.STRANGER.guid, trade), "the accepted trade was not removed")
assert(not Historical(tradeRef, old) and not Historical(leg, old), "erased exact lines survived in old knowledge")
local erased = ReadBook()
assert(not erased[19].main:find("Mira Reed", 1, true) and not erased[19].expanded:find("Mira Reed", 1, true),
    "erasure left the removed trade in Copy")
for i = 1, 30 do if i ~= 19 then assert(SameDay(afterLate[i], erased[i]), "erasure changed day " .. i) end end

local at = mock.now
ns.SaveDB()
Boot(at, Clone(AdventurersDiaryDB), Clone(AdventurersDiaryCharDB))
local reopened = ReadBook()
for i = 1, 30 do assert(SameDay(erased[i], reopened[i]), "reopen changed Copy on day " .. i) end
assert(Historical(questRef, old).record.title == TITLE, "the old revision did not persist across reopen")
assert(not Historical(leg, old) and not Historical(lateRef, old), "reload restored erased or future knowledge")
assert(#errors == 0, errors[1])

local claims, paragraphs, complete, versionPins, chapters = 0, 0, 0, 0, 0
local titleComplete, titlePins, withDetails = 0, 0, 0
local copiedDetails = { rows = 0, claims = 0, pins = 0 }
local readingOnlyDetails = { rows = 0, claims = 0, pins = 0 }
local function CountClaims(certificates, words)
    local count, pins = 0, 0
    for _, claim in ipairs(certificates or {}) do
        assert(type(claim.predicate) == "string" and claim.first >= 1 and claim.last <= #words,
            "a claim does not identify the printed clause")
        count = count + 1
        assert(claim.first <= claim.last and #claim.sources > 0, "a claim has no printed span or source")
        for _, source in ipairs(claim.sources or {}) do
            local recorded = claim.knowledge and Historical(source.ref, claim.knowledge)
            assert(recorded and recorded.knownFrom == source.version, "a surviving claim lost its original fact revision")
            pins = pins + 1
        end
    end
    return count, pins
end
local counted = {}
for i, day in ipairs(days) do
    if reopened[i].expanded then withDetails = withDetails + 1 end
    for _, row in ipairs(reopened[i].details or {}) do
        local stats = row.copied and copiedDetails or readingOnlyDetails
        stats.rows = stats.rows + 1
        local n, pins = CountClaims(row.evidence.claims, row.evidence.text)
        stats.claims, stats.pins = stats.claims + n, stats.pins + pins
    end
    if not counted[day.key] then
        counted[day.key], chapters = true, chapters + 1
        local edition = ns.PublishedBook.Get(owner, day.key)
        local _, pins = CountClaims(edition.titleClaims, edition.title)
        titlePins = titlePins + pins
        if edition.titleClaimsComplete then titleComplete = titleComplete + 1 end
        for _, part in ipairs(edition.parts) do
            for _, block in ipairs(part.blocks) do
                paragraphs = paragraphs + 1
                if block.claimsComplete then complete = complete + 1 end
                local n, refs = CountClaims(block.claims, block.text)
                claims, versionPins = claims + n, versionPins + refs
            end
        end
    end
end
assert(copiedDetails.rows > 0 and readingOnlyDetails.rows > 0, "the fixture must exercise copied and reader-only Details")
assert(claims > 0 and versionPins > 0, "the reopened book has no typed evidence at a durable version")
assert(complete == paragraphs, ("%d of %d published fixture paragraphs have complete typed evidence"):format(complete, paragraphs))

io.write("# Thirty-day Adventurers Diary replay\n\n",
    "Production capture and publication code, production reader and Copy, offline WoW API mock. ",
    "Fictional players and a supplied route fixture. All 30 days settled and reopened.\n\n",
    ("The reopened book has %d chapters, %d generated paragraphs, %d typed claims and %d verified fact-version bindings. ")
        :format(chapters, paragraphs, claims, versionPins),
    ("%d paragraphs carried complete typed coverage. %d of %d chapter titles had complete evidence with %d verified bindings.\n\n")
        :format(complete, titleComplete, chapters, titlePins),
    ("Checked %d main Copies and %d expanded Copies against the reader rows. "):format(#reopened, withDetails),
    ("All %d live Details appearances in Copy had complete evidence, with %d claims and %d verified fact-version bindings. ")
        :format(copiedDetails.rows, copiedDetails.claims, copiedDetails.pins),
    ("All %d reader-only Details appearances had complete evidence, with %d claims and %d verified bindings.\n\n")
        :format(readingOnlyDetails.rows, readingOnlyDetails.claims, readingOnlyDetails.pins),
    "The day 7 title correction cleared the already open Copy, preserved the authored note, and left the other 29 complete Copy entries unchanged. ",
    "Day 11's late event stayed out of the prior knowledge checkpoint. Day 19's erased receipt and exact outgoing leg were unavailable even at the earlier checkpoint.\n\n")

for i, reading in ipairs(reopened) do
    io.write(("## Day %02d\n\n### Main Copy\n\n"):format(i), reading.main, "\n\n")
    if reading.expanded then io.write("### Expanded Copy\n\n", reading.expanded, "\n\n") end
end
for _, i in ipairs({ 7, 19 }) do
    io.write(("## Day %02d before the change\n\n### Main Copy\n\n"):format(i), original[i].main, "\n\n")
    if original[i].expanded then io.write("### Expanded Copy\n\n", original[i].expanded, "\n\n") end
end
