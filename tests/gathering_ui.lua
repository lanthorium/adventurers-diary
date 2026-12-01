-- One vein visited on four distinct outings, with the story reachable
-- from the page and from the full map using the controller.
local T = ...
local mock, Eq, Check, Section = T.mock, T.Eq, T.Check, T.Section
local ns = T.Boot()
local G, J, Pad = ns.Gathering, ns.Journey, ns.UI.Pad
local map, place = 1442, "Windshear Crag"
mock.mapNames[map] = "Stonetalon Mountains"
local at = mock.now - 4 * ns.DAY
local j = J.Begin(ns.ownGUID, at - 120, 12, map)
local where = { mapID = map, x = 0.722, y = 0.595 }
local function Visit(day, outcome, fields)
    local t = at + (day - 1) * ns.DAY
    j.segments[#j.segments + 1] = J.Pack({ kind = "stop", from = t - 60, to = t + 120,
        mapID = map, x = where.x, y = where.y, r = 45, seconds = 180,
        subZone = place, levelFrom = 12, levelTo = 12 })
    local rec = { t = t, skill = "mining", subject = "Tin Vein", subZone = place,
        level = 12, site = 1, visit = day, attempts = 1, outcome = outcome }
    for key, value in pairs(fields or {}) do rec[key] = value end
    return J.Append(j, "gathering", rec, where)
end
local first = Visit(1, "interrupted", { early = 18, encounter = { retreat = true } })
local receipt = { { itemID = 2771, name = "Tin Ore", count = 3, first = true } }
Visit(2, "gathered", { returns = 1, combatAfter = true, escape = true, yield = receipt })
Visit(3, "gathered", { yield = { { itemID = 2771, name = "Tin Ore", count = 3 } } })
Visit(4, "gathered", { yield = { { itemID = 2771, name = "Tin Ore", count = 2 } } })

Section("the outing and the marked gathering spot")
ns.UI.ShowJournal()
ns.UI.SetJournalView("journey")
local page = ns.UI.JourneyPage()
local book = ns.UI.JournalFrame()
local function Mark()
    for i, plate in ipairs(page.plates) do
        if plate:IsShown() then
            for _, mark in ipairs(plate:Marks()) do
                if mark.what == "gathering" and mark.frame.action then
                    for _, moment in ipairs(mark.frame.spot.list) do
                        if moment.gather == first then return i, mark end
                    end
                end
            end
        end
    end
end
local index, mark
for _, tab in ipairs(T.DiaryPages(page)) do
    T.OpenDiaryPage(page, tab.i, tab.k)
    index, mark = Mark()
    if mark then break end
end
Check(mark ~= nil, "the risky attempt did not leave an actionable mark")
local entry, offset = page.open, page.entries.offset
mark.frame.scripts.OnMouseUp(mark.frame, "LeftButton")
local view = G.Card.View()
Check(view and view:IsShown(), "the gathering mark did not open its card")
Eq(view.rows[1].result:GetText(), "You moved away while the fight was underway. Your mining was interrupted.",
    "an unsuccessful attempt was presented as a harvest")
Check(view.rows[1].detail:GetText():find("recommended from level 18", 1, true),
    "the early visit lost its verified recommendation")
Check(view.rows[2].result:GetText():find("You got away", 1, true), "the later escape was lost")
Check(view.rows[2].detail:GetText():find("Tin Ore", 1, true), "the received ore was lost")
Check(view.rows[2].detail:GetText():find("came back here once", 1, true), "the later visit lost its site return")
Check(view.rows[2].detail:GetText():find("first recorded find of Tin Ore", 1, true), "the first ore was not named")
Check(view.rows[3].when:IsShown(), "the quiet visit was not included in the same history")
Check(not view.earlier:IsShown() and view.later:IsShown(), "the first leaf offered the wrong direction")
Check(view.sheet:GetHeight() < 510, "the gathering card does not fit the journal")
view.later:Click()
Check(view.earlier:IsShown() and not view.later:IsShown(), "the last leaf offered the wrong direction")
Check(not view.rows[2].result:IsShown(), "an old result remained on a short leaf")
view.earlier:Click()
Check(view.rows[3].result:IsShown(), "the earlier dates were lost after turning back")
view.back:Click()
Eq(page.open, entry, "reading the history moved away from the outing")
Eq(page.entries.offset, offset, "reading the history scrolled the contents")

Section("the pad can read the visits and return to the mark")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local catcher = Pad.Catcher(book)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Pad.Top().EnterMarks(index)
Check(Pad.Top().focus:Focus(mark.key, "marks"), "the pad cannot reach the gathering mark")
Press("PAD1")
Eq(Pad.Top().key, "gathering-trips", "A did not open the leaf")
Check(Pad.Top().focus:Focus("later", "trips"), "the pad cannot reach the other dates")
Press("PAD1")
Eq(view.page, 2, "A did not turn the leaf")
Press("PAD2")
Check(not view:IsShown(), "B did not put the leaf away")
Eq(Pad.Top().focus:Current().key, mark.key, "the map lost its mark on return")

ns.UI.YourDiary.OpenFull(map, entry)
local focus = Pad.Top().focus
local full
for _, item in ipairs(focus.groups.full.items) do
    if item.frame.what == "gathering" and item.action then full = item; break end
end
Check(full ~= nil, "the whole map lost the gathering action")
focus:Set(full)
Press("PADLSTICK")
Check(view:IsShown(), "the whole map shortcut does not open the same story")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, full.key, "returning moved the whole map's focus")

Section("routine work and a fight already told on the same outing")
local lines
for _, paragraph in ipairs(ns.UI.JourneyText.Paragraphs()) do
    if paragraph.key == "gathering" then lines = paragraph.lines; break end
end
Check(lines ~= nil, "gathering had no place in the outing prose")
local mine = { skill = "mining", outcome = "gathered", site = 1 }
local herbs = { skill = "herbalism", outcome = "gathered", site = 3 }
Eq(lines({ gathering = { mine, { skill = "mining", outcome = "gathered", site = 2 }, herbs } }),
    "I mined at two stops. I gathered herbs.",
    "ordinary gathering was repeated or lost its count")
Eq(lines({ gathering = { { skill = "skinning", outcome = "gathered", site = 4 },
    { skill = "skinning", outcome = "gathered", site = 4 } } }), "I did some skinning.",
    "different animals at one stop should count as a single stop")
Check(G.Details({ skill = "mining", returns = 1, exactReturn = true }):find("the same vein once", 1, true),
    "an exact return lost the same vein in the card")
local risky = { skill = "herbalism", subject = "Briarthorn", outcome = "gathered", combatAfter = true,
    activeThreat = 2, highestFoe = 28 }
Eq(G.Summary(risky), "You picked Briarthorn. Combat began just after you gathered.",
    "combat timing was presented as a verified escape")
Eq(G.Details(risky), "Two hostile creatures were nearby. The highest was level 28.",
    "the observed nearby threats were not named conservatively")
local skin = { skill = "skinning", subject = "Sunscale Lashtail", outcome = "gathered", firstBeast = true }
Eq(G.Summary(skin), "You skinned Sunscale Lashtail.", "a skinning was presented as the player's kill")
Eq(G.Details(skin), "It was the first of its kind in your diary.", "the first beast of its kind was lost")
risky.combatAfter, risky.duringCombat = nil, true
Eq(G.Summary(risky), "You picked Briarthorn. You started gathering during combat.",
    "a successful cast that started in combat lost its timing")

Section("a routine fight and a successful retry stay in visit history")
local t = first.t + 180
local routine = J.Append(j, "gathering", { t = t, skill = "herbalism", subject = "Stranglekelp",
    site = 98, visit = 1, attempts = 2, interruptions = 1, outcome = "gathered",
    encounter = { started = t, t = t + 13 }, recovery = { started = t, t = t + 13 } }, where)
local quiet = ns.JourneyRecap.Gather(j, t, t + 30, { sessions = {}, notes = {}, visits = {} })
Eq(quiet.gathering[1], routine, "the quiet harvest was lost from the outing's records")
Eq(#quiet.gatheringLead, 0, "a routine fight and retry earned a gathering mark")
local quietPlan = ns.UI.JourneyText.PlanOuting(quiet, j)
Eq(quietPlan.episodes[quiet], nil, "a repeat pick and nearby fight earned a headline")
local quietStory = ns.UI.JourneyText.OutingStory(quiet, t + 30, {}, quietPlan)
Check(table.concat(quietStory.details, " "):find("I gathered herbs.", 1, true),
    "Details retains the ordinary gathering without suggesting danger")
Eq(G.Summary(routine), "You picked Stranglekelp.", "the history dressed up the ordinary retry as danger")
Check(G.Details(routine):find("One attempt was interrupted.", 1, true), "visit history lost the interrupted attempt")
Eq(lines({ gathering = { risky } }), "I picked Briarthorn.",
    "routine combat timing took over the story of a threatened gather")

local overlap = { skill = "herbalism", subject = "Briarthorn", outcome = "gathered",
    encounter = { started = t, t = t + 13, duringCast = true } }
Check(G.Highlight(overlap), "combat beginning during a successful pick lost its mark")
Eq(lines({ gathering = { overlap } }), "I picked Briarthorn. The fight began while I was gathering.",
    "the successful pick lost its verified combat timing")
local returned = { skill = "mining", subject = "Mithril Vein", outcome = "gathered",
    recovery = { started = t, t = t + 13, returned = true } }
Check(G.Highlight(returned), "an observed return after the fight lost its mark")
Eq(lines({ gathering = { returned } }), "I went back after the fight. I mined Mithril Vein.",
    "the follow-through after a real return was lost")

Section("a visible rare yield shares its outing with a stronger danger story")
local anotherNode = J.Append(j, "gathering", { t = first.t + 15, skill = "mining", subject = "Rich Thorium Vein",
    subZone = place, level = 12, site = 2, visit = 1, attempts = 1, outcome = "gathered",
    yield = { { itemID = 12363, name = "Arcane Crystal", count = 2 },
        { itemID = 10620, name = "Thorium Ore", count = 4 } } }, { mapID = map, x = 0.730, y = 0.595 })
ns.UI.RefreshJourneyPage(false)
local rareMark, dangerMark
for _, tab in ipairs(T.DiaryPages(page)) do
    T.OpenDiaryPage(page, tab.i, tab.k)
    for _, plate in ipairs(page.plates) do
        for _, candidate in ipairs(plate:Marks()) do
            for _, moment in ipairs(candidate.frame.spot and candidate.frame.spot.list or {}) do
                if moment.gather == anotherNode then rareMark = candidate end
                if moment.gather == first then dangerMark = candidate end
            end
        end
    end
    if rareMark and dangerMark then break end
end
Check(rareMark and dangerMark, "the risky attempt swallowed the rare find's map entry")
rareMark.frame.scripts.OnMouseUp(rareMark.frame, "LeftButton")
local result, detail
for _, row in ipairs(view.rows) do
    if row.result:IsShown() and row.result:GetText():find("Rich Thorium Vein", 1, true) then
        result, detail = row.result:GetText(), row.detail:GetText()
        break
    end
end
Check(result and result:find("2 × Arcane Crystal", 1, true),
    "the card didn't name the vein and confirmed quantity")
Check(detail:find("Thorium Ore", 1, true) and not detail:find("Arcane Crystal", 1, true),
    "the harvest detail repeated the noteworthy find or lost the ordinary ore")
Check(lines({ gathering = { first, anotherNode } }):find("Arcane Crystal", 1, true),
    "the outing prose did not mention the separate rare find")
view.back:Click()

Section("the outdoor find and its recorded source read on the same sheet")
local outdoor = G.Loot(j, { t = first.t + 25, subZone = place, level = 12,
    mapID = map, x = 0.732, y = 0.595 }, "Battered Chest")
G.Yield(j, outdoor, 90099, "Crystalline Curio", nil, 1, 3)
G.Card.Open({ { gather = anotherNode }, { gather = outdoor } })
Eq(view.title:GetText(), "Finds along the way", "the ordinary drop was described as a gathering trip")
Eq(view.rows[2].result:GetText(), "You looted Crystalline Curio from Battered Chest.",
    "the outdoor drop lost its actual recipient or source")
Check(view.sheet:GetHeight() < 510, "the two loot stories do not fit the journal")
view.back:Click()

Section("a close call and the later ore read together on the dated leaf")
local followed = G.List(j)[2]
local fightAt, started = first.t + 30, first.t - 5
followed.t = first.t + 75
first.encounter = { started = started, t = fightAt, mapID = map, retreat = true, attacker = "ogre" }
first.leftBehind = true
followed.combatAfter, followed.escape = nil, nil
followed.recovery = { started = started, t = fightAt, mapID = map, retreat = true, returned = true, sameVein = true }
local close = ns.CloseCalls
local call = close.RecordFight(j, { t = fightAt, seconds = fightAt - started }, where)
local unrelated = close.RecordFight(j, { t = fightAt, seconds = 10 }, where)
Check(ns.Custom.Edit("close", call, { description = "The ogre turned back.", pct = 8 }, true),
    "the gather's fight could not be marked as a close call")
Check(ns.Custom.Edit("close", unrelated, { description = "A separate fight." }, true),
    "the unrelated fight could not be marked as a close call")
local context = { sessions = {}, notes = {}, visits = {} }
local together = ns.JourneyRecap.Gather(j, first.t - 1, followed.t + 1, context)
local words = lines(together)
Check(words:find("same vein after the fight", 1, true) and words:find("3 × Tin Ore", 1, true),
    "the outing did not lead with the complete account of the fight and ore")
Check(words:find("The ogre turned back.", 1, true) and not words:find("8%%"),
    "the authored account leads without a health measurement: " .. words)
local separate = close.Lines(together)
Check(separate and separate:find("A separate fight.", 1, true) and not separate:find("The ogre turned back.", 1, true),
    "a linked call was repeated or confused with another fight ending in the same second")
local pageStory = ns.UI.JourneyText.PlanOuting(together, j).episodes[together]
Eq(pageStory.text, "An ogre came after me. I was interrupted while mining. I went back to the same vein after the fight. This time I gathered 3 × Tin Ore.",
    "the attempted work, the recorded encounter and the yield read in order")
Check(table.concat(pageStory.sources or {}, " "):find("8%%"), "the marked health remains available in Details")
local linkedStory = ns.UI.JourneyText.PlanOuting(together, j).claimed
Check(linkedStory[first] and not linkedStory[call],
    "the interruption is consumed by the story, and the separate close call remains available")
G.Card.Open({ { gather = followed } })
local joinedVisit = view.rows[2].result:GetText()
Check(joinedVisit:find("The ogre turned back.", 1, true) and joinedVisit:find("3 × Tin Ore", 1, true),
    "the gathering card did not keep the marked fight and the ore together")
view.back:Click()
ns.Custom.Hide(call)
together = ns.JourneyRecap.Gather(j, first.t - 1, followed.t + 1, context)
Check(not together.gatheringCloseCall and not lines(together):find("The ogre turned back.", 1, true),
    "a hidden call resurfaced through the gathering story")
G.Card.Open({ { gather = followed } })
Check(view.rows[1].result:GetText():find("left without gathering while the fight", 1, true), "the earlier retreat was lost")
local recoveryWords = view.rows[2].result:GetText()
Check(recoveryWords:find("same vein after the fight", 1, true) and recoveryWords:find("3 × Tin Ore", 1, true),
    "the selected dated card left the close call and harvest on separate pages")
Check(view.sheet:GetHeight() < 510, "the combined account does not fit the diary page")
view.back:Click()

Section("the gathering leaf links a witness to the selected node")
local nextVisit = J.Append(j, "gathering", { t = first.t + 210, skill = "mining", subject = "Tin Vein",
    subZone = place, level = 12, site = 99, attempts = 2, outcome = "attempted" }, where)
local contested = { { node = "vein-one", at = nextVisit.t, reason = "busy" },
    { node = "vein-two", at = nextVisit.t + 10, reason = "depleted" } }
local known = { guid = "Player-1-100", name = "Nera Millstone" }
local other = { guid = "Player-1-101", name = "Calluna Ravenshield" }
ns.Characters.Observe(known.guid, { first = "Nera", surname = "Millstone" })
local savedNode, savedGUID
G.ContestEntries = function(rec) return rec == nextVisit and contested or {} end
G.ContestCandidates = function(rec, node)
    if rec == nextVisit and node == contested[2].node then return { known, other } end
    return {}
end
G.SetContestPlayer = function(rec, node, guid)
    if rec ~= nextVisit or node ~= contested[2].node then return false end
    savedNode, savedGUID, contested[2].guid = node, guid, guid
    return true
end
G.Card.Open({ { gather = nextVisit } })
Check(view.rows[1].witness and view.rows[1].witness:IsShown(), "the blocked nodes have no witness action on their visit")
view.rows[1].witness:Click()
Check(view.choices[2]:IsShown(), "the second distinct vein has no independent choice")
view.choices[1]:Click()
Check(view.choiceEmpty:IsShown(), "an empty sightings list gives no feedback")
view.choiceBack:Click()
view.choices[2]:Click()
Check(not savedNode and view.choices[1]:GetText() == known.name, "opening the picker linked a player or hid their name")
view.choices[1]:Click()
Eq(savedNode, contested[2].node, "the witness was attached to the wrong vein")
Eq(savedGUID, known.guid, "the chosen player was lost")
Check(view.choices[2]:GetText():find(known.name, 1, true), "the vein list did not reflect the selected player")
view.choiceBack:Click()

Section("the controller can correct and clear the same link")
Check(Pad.Top().focus:Focus("witness:1", "trips"), "the controller cannot reach the witness action")
Press("PAD1")
Check(Pad.Top().focus:Focus("choice:2", "trips"), "the controller cannot reach the second blocked vein")
Press("PAD1")
Check(Pad.Top().focus:Focus("choice:2", "trips"), "the controller cannot reach a second player")
Press("PAD1")
Eq(savedGUID, other.guid, "the controller's corrected player was lost")
Press("PAD1")
Check(Pad.Top().focus:Focus("choice-clear", "trips"), "the controller cannot clear an existing link")
Press("PAD1")
Eq(savedGUID, nil, "clearing the link retained the player")
Press("PAD2")
Eq(Pad.Top().focus:Current().key, "witness:1", "B did not return to the visit action")
Press("PAD2")

Section("a personal mark can report a witnessed harvest before a cast")
local marker = { marker = true, ref = "moment:42", id = 42, at = nextVisit.t }
local report
G.ContestReportCandidates = function(mark) return mark == marker and { known, other } or {} end
G.ReportContest = function(mark, skill, guid)
    report = { marker = mark, skill = skill, guid = guid }
    return nextVisit, contested[2].node
end
Check(G.Card.OpenReport(marker), "the mark cannot open the gathering report")
Check(Pad.Top().focus:Focus("choice:1", "trips"), "the controller cannot choose what they saw")
Press("PAD1")
Eq(view.choiceTitle:GetText(), "Who did you see mining?", "the chosen profession changed on the person page")
Check(not report, "choosing a profession wrote a report before a person was selected")
Check(Pad.Top().focus:Focus("choice:1", "trips"), "the controller cannot choose the miner")
Press("PAD1")
Check(report and report.marker == marker and report.skill == "mining" and report.guid == known.guid,
    "the report did not retain the mark, profession and explicit person")
Check(view.rows[1].witness:IsShown(), "the saved report did not return to the gathering leaf")
Press("PAD2")

Section("the picker pages through nearby names and recovers from a stale choice")
local nearby = {}
for i = 1, 8 do
    nearby[i] = { guid = "Player-1-20" .. i, name = ("Longhammer Lightbringer %d"):format(i) }
end
G.ContestReportCandidates = function() return nearby end
G.ReportContest = function() return nil end
G.Card.OpenReport(marker)
view.choices[2]:Click()
Check(view.choiceLater:IsShown() and not view.choiceEarlier:IsShown(), "eight names are not paged")
Check(view.sheet:GetHeight() < 510, "the full chooser does not fit over the book")
Check(Pad.Top().focus:Focus("choice-later", "trips"), "the controller cannot find more nearby names")
Press("PAD1")
Eq(view.choices[1]:GetText(), nearby[7].name, "paging lost the seventh name")
Check(not view.choices[3]:IsShown() and view.choiceEarlier:IsShown(), "a short last page retained stale names")
local oldName = nearby[7].name
nearby = { known }
ns.Fire("SD_DIARY_CHANGED")
Eq(view.choices[1]:GetText(), oldName, "a diary refresh shifted names under the current choice")
view.choices[1]:Click()
Check(view.choiceError:IsShown() and view.choices[1]:GetText() == known.name,
    "a stale choice closed or blocked recovery instead of refreshing the names")
Press("PAD2")
Press("PAD2")
