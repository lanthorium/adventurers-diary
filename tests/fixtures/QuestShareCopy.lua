-- Reuse the production combat and quest capture from the Wetlands fixture.
local ShareCopy = {}

function ShareCopy.Run(root, mock, variant, addonRoot)
    local Wetlands = dofile(root .. "/tests/fixtures/WetlandsCopy.lua")
    local adjacent = variant == "adjacent" or variant == "differentAttempt" or variant == "noted"
    local quest = variant == "second" and { id = 90121, title = "A Dispatch for Dun Modr" } or nil
    local captured = Wetlands.Capture(mock, addonRoot or root, root,
        adjacent and "partyCompanyNoObjective" or variant == "second" and "partyContrast" or "partyCompany", quest)
    local ns, journey, start = captured.ns, captured.journey, captured.start
    local companion = captured.observations.people[2]
    local place = journey.segments[1]
    local handIn = assert(journey.questEpisodes[#journey.questEpisodes])
    assert(handIn.state == "turnedIn")
    handIn.handInNpcID, handIn.handInNpcName = 14190, "Warden Rowan"
    ns.Journey.Revise(journey, "questEpisodes", handIn)
    if variant == "adjacent" then assert(ns.Diary.Add(companion, { quiet = true })) end
    if adjacent then
        ns.Sessions.New({ source = "group", startedAt = start + 140, endedAt = handIn.t + 1,
            participants = { [companion] = { since = start + 140, last = handIn.t, seconds = 31 } },
            questTurnIns = { { t = handIn.t, questID = handIn.questID, title = handIn.title,
                participants = { [companion] = "nearby" } } },
        })
    end
    local shareAt = start + (adjacent and 142 or 96)
    local share = assert(ns.ChapterEvidence.Append(journey, {
        kind = "partyQuest", state = "acceptedShare", guid = companion, nearby = true,
        me = ns.ownGUID, t = shareAt, questID = handIn.questID,
        cycle = variant == "differentAttempt" and ns.NewJourneyID() or handIn.cycle, title = handIn.title,
    }, place))
    if variant == "noted" then
        assert(ns.JournalMemories.SetEncounterNote(ns.ownGUID,
            { ref = "chapter-evidence:" .. share.diaryRecordID, at = shareAt }, "I kept watch by the bridge."))
    end
    if variant == "busy" then
        for i = 1, 10 do
            assert(ns.Journey.Append(journey, ns.TravelMilestones.list, {
                kind = "flight", t = start + i * 18, name = "Flight stop " .. i, nodeID = 300 + i,
            }, place))
        end
    end
    ns.Journey.Touch()
    local main = Wetlands.Copy(ns, start, false)
    local details = Wetlands.Copy(ns, start, true)
    local result = { main = main, details = details, shareAt = shareAt, handInAt = handIn.t,
        shareClock = ns.UI.Format.Clock(shareAt, true),
        shareRef = ns.History.Ref(share), handInRef = ns.History.Ref(handIn) }
    if variant == "busy" or variant == "adjacent" then
        local diary = ns.UI.YourDiary
        mock.now = mock.now + ns.Sittings.GAP + 160
        diary.BookText.Settle(mock.now)
        local settled, page = Wetlands.Copy(ns, start, false)
        result.settled = settled
        local entry = page.recap.entries[page.open]
        local edition = assert(ns.PublishedBook.Get(ns.ownGUID, ns.JourneyDays.OutingRef(entry.outings[page.piece])))
        result.parts = edition.parts
        local proposal = assert(diary.BookRewritePreview(page, entry))
        assert(diary.BookRewriteAccept(proposal))
        result.rewritten = Wetlands.Copy(ns, start, false)
        result.rewrittenDetails = Wetlands.Copy(ns, start, true)
        if variant == "adjacent" then
            local evidence = ns.ChapterEvidence.List(journey)
            for i, record in ipairs(evidence) do
                if record == share then table.remove(evidence, i); break end
            end
            assert(ns.History.EraseRevision(ns.ownGUID, result.shareRef))
            ns.Journey.Touch()
            result.repaired = Wetlands.Copy(ns, start, false)
        end
    end
    assert(#captured.errors == 0, captured.errors[1])
    return result
end

if arg[0]:match("QuestShareCopy%.lua$") then
    local root = assert(arg[0]:match("^(.*)tests[/\\]fixtures[/\\]QuestShareCopy%.lua$")) .. "."
    local output = ShareCopy.Run(root, dofile(root .. "/tests/wowmock.lua"), arg[1] or "busy", arg[2])
    print(output.main .. "\n\n--- Expanded Copy ---\n\n" .. output.details)
    if output.rewritten then print("\n--- Rewritten Copy ---\n\n" .. output.rewritten) end
    if output.repaired then print("\n--- Repaired Copy ---\n\n" .. output.repaired) end
end
return ShareCopy
