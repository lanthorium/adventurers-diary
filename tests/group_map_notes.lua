local T = ...
local mock, F, Check = T.mock, T.F, T.Check
local ns = T.Boot()
local map, now = 1412, mock.now
local from = now - 1800
local where = { mapID = map, x = 0.46, y = 0.52, subZone = "Amber Cave" }
local journey = ns.Journey.Begin(ns.ownGUID, from, F.SELF.level, map)
journey.segments = {
    { kind = "stop", from = from, to = from + 400, mapID = map, x = 0.45, y = 0.52,
        seconds = 400, subZone = "Dry Gulch" },
    { kind = "stop", from = from + 400, to = now, mapID = map, x = where.x, y = where.y,
        seconds = 1400, subZone = where.subZone },
}

local function Companion(guid, name, first, last, source, location, observed)
    ns.Characters.Observe(guid, { first = name })
    ns.Diary.Add(guid, { source = "test" })
    local session = ns.Sessions.New({ me = ns.ownGUID, source = source, startedAt = first, endedAt = last,
        participants = { [guid] = { since = first, last = last, seconds = last - first, near = { { first, last } } } } })
    if source == "group" then
        ns.Interactions.Add(guid, "group_join", { time = first, session = session.id, where = location or where,
            context = observed and { observed = true } or nil })
    end
    return session
end

local guide, hunter, scout, passer = F.STRANGER.guid, F.FRIEND.guid, "Player-1-0000ABCD", "Player-1-0000ABCE"
local questSession = Companion(guide, "Alda", from + 50, from + 200, "group", nil, true)
local hunt = Companion(hunter, "Bram", from + 100, from + 220, "group")
local scoutGroup = Companion(scout, "Cora", from + 300, from + 510, "group", { mapID = 1413, x = 0.8, y = 0.8 })
ns.Characters.Observe(passer, { first = "Daro" })
ns.Diary.Add(passer, { source = "test" })
scoutGroup.participants[passer] = { since = from + 305, last = from + 510, seconds = 205,
    near = { { from + 305, from + 510 } } }
local remote = "Player-1-0000ABCF"
ns.Characters.Observe(remote, { first = "Edda" })
scoutGroup.participants[remote] = { since = from + 300, last = from + 510, seconds = 0, near = {} }

local quest = { kind = "partyQuest", state = "acceptedShare", guid = guide,
    questID = 91015, cycle = 1, t = from + 90, title = "Lanterns for the Road", nearby = true }
ns.ChapterEvidence.Append(journey, quest, where)
ns.ChapterEvidence.Append(journey, { kind = "partyQuest", state = "held", me = ns.ownGUID,
    guid = scout, questID = 91016, cycle = 1, t = from + 420, title = "The Lone Errand", nearby = true }, where)
hunt.participants[hunter].rares = { { time = from + 145, actorGUID = hunter, role = "actor", kind = "rareelite",
    name = "Ridgeback Matriarch" } }
ns.Journey.Touch()

local function Notes()
    ns.UI.ShowJournal()
    ns.UI.RefreshJourneyPage()
    local page = ns.UI.JourneyPage()
    local notes, titles = {}, {}
    for _, plate in ipairs(page.plates) do
        if plate:IsShown() then
            for _, item in ipairs(plate.margin or {}) do
                if item.kind == "person" then notes[item.g.guid] = item.note end
            end
            for i = 1, plate.hover.used do
                local mark = plate.hover[i]
                local tip = mark.tip and mark.tip()
                if tip then titles[#titles + 1] = tip[1][1] end
            end
        end
    end
    return notes, titles
end

local function Contains(note, text)
    return note and note.note.what and note.note.what:find(text, 1, true)
end

local function TipContains(note, text)
    for _, line in ipairs(note and note.tip and note.tip() or {}) do
        if line[1]:find(text, 1, true) then return true end
    end
end

T.Section("a map pin names the companions whose observations placed it")
local notes, titles = Notes()
local pinTitles = table.concat(titles, "\n")
Check(pinTitles:find("With [^\n]*Cora"), "the pin includes the companion observed here")
Check(not pinTitles:find("Edda", 1, true), "the pin must not add a remote member from the same session")
Check(pinTitles:find("With [^\n]*Cora[^\n]*Daro"), "the pin includes both companions observed at the same spot")

T.Section("map margin notes lead with the supported shared activity")
Check(Contains(notes[guide], "Lanterns for the Road"), "the quest she accepted appears on her margin note")
Check(Contains(notes[hunter], "Party killed Ridgeback Matriarch"), "the confirmed kill appears on his margin note")
Check(Contains(notes[scout], "Amber Cave"), "the observed shared arrival appears on her margin note")
Check(not Contains(notes[scout], "The Lone Errand"), "merely holding a quest does not establish shared work")
Check(Contains(notes[passer], "together") and not TipContains(notes[passer], "Amber Cave"),
    "being nearby during someone else's party session does not establish a party outing")
local Clock = ns.UI.Format.Clock
Check(TipContains(notes[guide], "Grouped at " .. Clock(from + 50)), "the observed join uses its time, not the map pin")
Check(TipContains(notes[hunter], "In a group by " .. Clock(from + 100)), "an older roster appearance uses qualified timing")
Check(TipContains(notes[scout], "Together here by " .. Clock(from + 300)), "a join elsewhere leaves only local timing")
Check(TipContains(notes[guide], "Lanterns for the Road") and TipContains(notes[guide], "2\194\160min together"),
    "the full quest name and duration are readable on the note even if the margin is crowded")

T.Section("coincidence, distance and old kill reports do not supply the reason")
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", guid = guide, me = ns.ownGUID, joint = true,
    nearby = true, questID = 91017, t = from + 195, peerAt = from + 205, title = "A Different Group" }, where)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", guid = guide, me = ns.ownGUID, joint = true,
    nearby = true, questID = 91018, t = from + 105, peerAt = from + 115, title = "Over the Hills" },
    { mapID = map, x = 0.95, y = 0.05 })
hunt.participants[hunter].rares[#hunt.participants[hunter].rares + 1] = { time = from + 105,
    confirmation = false, actorGUID = hunter, role = "actor", kind = "rareelite", name = "Unnamed Menace" }
ns.Journey.Touch()
notes = Notes()
Check(TipContains(notes[guide], "Lanterns for the Road"), "a peer hand-in after the local group and one off the print do not replace it")
Check(TipContains(notes[hunter], "Party killed Ridgeback Matriarch"), "an explicitly unconfirmed rare does not replace the kill")

T.Section("same-quest evidence and a joint hand-in have distinct wording")
ns.Journey.Append(journey, "questEpisodes", { questID = 91016, cycle = 1, state = "progress", t = from + 420,
    title = "The Lone Errand" }, where)
ns.Journey.Touch()
notes = Notes()
Check(TipContains(notes[scout], "Both on “The Lone Errand”"), "personal progress with contemporaneous shared quest evidence names the quest")
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", guid = scout, me = ns.ownGUID, joint = true,
    nearby = true, questID = 91016, t = from + 450, peerAt = from + 451, title = "The Lone Errand" }, where)
notes = Notes()
Check(TipContains(notes[scout], "Turned in “The Lone Errand” together"), "a joint hand-in takes precedence over active quest context")

T.Section("an attributed kill can resolve a recent fatal fight against an ordinary creature")
hunt.participants[hunter].rares = nil
ns.Journey.Append(journey, "deaths", { t = from + 82, npcID = 902, name = "Gulch Raider" }, where)
ns.Interactions.Add(hunter, ns.Witnesses.AID, { time = from + 115, session = hunt.id, where = where,
    context = { evidence = 1, method = "party_kill", action = "kill", actionAt = from + 110, grouped = true,
        npcID = 903, name = "Gulch Raider" } })
notes = Notes()
Check(not TipContains(notes[hunter], "Gulch Raider"), "a different creature with the same name is not linked to the death")
ns.Interactions.Add(hunter, ns.Witnesses.AID, { time = from + 163, session = hunt.id, where = where,
    context = { evidence = 1, method = "party_kill", action = "kill", actionAt = from + 160, grouped = true,
        npcID = 902, name = "Gulch Raider" } })
notes = Notes()
Check(TipContains(notes[hunter], "Party killed a Gulch Raider"), "the verified retried fight supplies a useful reason")

T.Section("a local parting can close a shared outing on the map")
local parting = { mapID = map, x = 0.45, y = 0.52, subZone = "Dry Gulch" }
local reconciled = ns.Interactions.Add(guide, "group_leave", { time = from + 200, session = questSession.id, where = parting })
notes = Notes()
Check(not TipContains(notes[guide], "no longer in the same group"), "a roster reconciliation cannot place a parting")
ns.Interactions.Remove(guide, reconciled)
ns.Interactions.Add(hunter, "group_leave", { time = from + 300, session = hunt.id, where = parting,
    context = { observed = true } })
notes = Notes()
Check(not TipContains(notes[hunter], "no longer in the same group"), "a late roster departure cannot place a parting here")
ns.Interactions.Add(guide, "group_leave", { time = from + 200, session = questSession.id, where = parting,
    context = { observed = true } })
notes = Notes()
Check(TipContains(notes[guide], "We were no longer in the same group when I went on from Dry Gulch to Amber Cave."),
    "a local live departure and the next named stop finish the outing")
ns.Interactions.Add(guide, "group_join", { time = from + 240, session = false, where = parting,
    context = { observed = true } })
notes = Notes()
Check(not TipContains(notes[guide], "no longer in the same group"), "regrouping before the next stop leaves the outing open")

T.Section("short meetings with a recorded party use the relationship instead of filler")
local brief = questSession.participants[guide]
brief.last, brief.seconds, brief.near = from + 70, 20, { { from + 50, from + 70 } }
ns.Journey.Touch()
notes = Notes()
Check(notes[guide] and notes[guide]:What():find("In my party", 1, true), "a short local guest has a readable party caption")
Check(not TipContains(notes[guide], "a moment together"), "the tooltip does not repeat a generic duration")
Check(TipContains(notes[guide], "Grouped at " .. Clock(questSession.startedAt)), "the dated join is still readable")

T.Section("steady company has its own wording on the map")
Companion(guide, "Alda", from + 570, now - 30, "group", nil, true)
ns.Journey.Touch()
notes = Notes()
Check(notes[guide] and notes[guide]:What():find("Most of the outing together", 1, true), "the regular companion is distinguished from a short guest")
