local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Text, Diary, Book = ns.UI.JourneyText, ns.UI.YourDiary, ns.PublishedBook
local owner = ns.ownGUID
local day = ns.DayStart(Book.StartedAt()) + T.DAY + 10 * 3600
local later = day + T.DAY
local spot = { mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill", x = 0.54, y = 0.51 }
local journey = ns.Journey.Begin(owner, day, 12, spot.mapID)
local bell, clue, ending, recurring = 990001, 990002, 990003, 990004
local base = "I carried the cracked bell back to the ferry."
local branch = "I brought the cracked bell to the ferryman who had rung it."
local alternative = "I gave the cracked bell to someone other than the ferryman."
local conclusion = "I set the old bell beside its clapper.\n\nThere was enough left to ring it again."
local genericEnding = "I returned the clapper to the ferry."
local repetition = "I brought another rope to the ferry and left it with the spare lines."
local ordinaryRope = "I brought a length of rope to the ferry."

local root = ((arg[0] or ""):match("^(.*)[/\\]") or "tests") .. "/.."

local function Stop(at)
    return { kind = "stop", from = at, to = at + 600, seconds = 600, mapID = spot.mapID,
        subZone = spot.subZone, x = spot.x, y = spot.y, r = 20, levelFrom = 12, levelTo = 12 }
end

local sitting = { from = later, to = later + 600, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
journey.sittings = ns.Sittings.Lines({ { from = day, to = day + 600 }, sitting })
journey.segments = { Stop(day), Stop(later) }

local function Record(id, cycle, at, title, build, npc, state)
    return ns.Journey.Append(journey, "questEpisodes", { t = at, questID = id, cycle = cycle,
        title = title, state = state or "turnedIn", gameBuild = build, handInNpcID = npc }, spot)
end

local function Plan(record, asLead)
    local scope = ns.JourneyRecap.Gather(journey, record.t, record.t + 1,
        { me = owner, sessions = {}, notes = {}, visits = {} }, nil, true)
    scope.kind = "day"
    if asLead then scope.passage = { kind = "quest", t = record.t, name = record.title, record = record } end
    local plan = Text.PlanOuting(scope, journey)
    if asLead then return plan.episodes[scope] end
    local id = ("quest:%s:%s"):format(record.questID, record.cycle)
    for _, episode in ipairs(plan.options[scope]) do
        if episode.id == id then return episode end
    end
end

T.Section("a research-only manuscript cannot appear in the dated diary")
local draftProse = "I found a silver bell beneath the old ferry."
Eq(ns.QuestPassages.Research("quest", bell), nil, "the public addon starts without a research manuscript")
ns.LoadQuestResearch = function()
    return { quest = { [bell] = { passages = { { prose = draftProse, review_status = "draft" } } } } }
end
local manuscript = assert(ns.QuestPassages.Research("quest", bell))
Eq(manuscript.passages[1].prose, draftProse, "a development manuscript can still be read")
local draftHandIn = Record(bell, 100, later + 1, "The Ferry Bell", 69893)
local generic = assert(Plan(draftHandIn))
Check(not generic.researchPassage and generic.text ~= draftProse, "a draft is unavailable to the writer")

assert(loadfile(root .. "/tests/fixtures/QuestPassages.lua"))("social_diary", ns)

T.Section("conditions choose one passage and require recorded evidence")
local known = Record(bell, 1, day + 20, "The Ferry Bell", 69893, 41)
Eq(Plan(known).text, branch, "the observed recipient chooses the matching variant")
local unknown = Record(bell, 2, day + 30, "The Ferry Bell", 69893)
Eq(Plan(unknown).text, base, "an unknown recipient supports neither branch")
local other = Record(bell, 3, day + 40, "The Ferry Bell", 69893, 42)
Eq(Plan(other).text, alternative, "a known different recipient proves exclusion")
local legacy = Record(bell, 4, day + 50, "The Ferry Bell")
Check(Plan(legacy).text ~= base, "unversioned hand-ins need author-approved compatibility")
local changed = Record(bell, 5, day + 60, "The Ferry Bell", 69894)
Check(Plan(changed).text ~= base, "a different build stays with generic wording")
local titleMissing = Record(bell, 19, day + 65, nil, 69893)
Eq(Plan(titleMissing).title, "The Ferry Bell", "an observed hand-in can use its researched title when the client missed it")
Eq(Plan(titleMissing).text, base, "the canonical quest ID still selects the story")
local onlyObjectives = Record(bell, 6, day + 70, "The Ferry Bell", 69893, nil, "objectivesMet")
Check(Plan(onlyObjectives).text ~= base, "objective completion cannot publish hand-in prose")
local first = Record(recurring, 7, day + 80, "Ferry Rope", 69893)
local repeatVisit = Record(recurring, 8, day + 90, "Ferry Rope", 69893)
Eq(Plan(first).text, ordinaryRope, "the base entry can stand alone")
Eq(Plan(first).automatic, false, "routine standalone prose preserves the diary's selection rules")
Eq(Plan(first, true).text, ordinaryRope, "the authored wording can replace a quiet quest lead already chosen by the diary")
Eq(Plan(repeatVisit).text, repetition, "a prior observed cycle can support repetition")

local title = "Ferry Rope"
Record(recurring, 20, day + 91, title, nil, nil, "accepted")
Record(recurring, 21, day + 92, title, nil, nil, "accepted")
Record(recurring, 21, day + 93, title, nil, nil, "objectivesMet")
local partial = Record(recurring, 20, day + 94, title, 69893)
Eq(Plan(partial).text, repetition, "the other cycle cannot supply objective completion")
local full = Record(recurring, 21, day + 95, title, 69893)
Eq(Plan(full).text, "I took on the work for the ferry and finished it before I brought the rope in.",
    "acceptance and completed objectives in the same cycle support the richer version")

T.Section("earlier own history supports an arc while future or simultaneous knowledge cannot")
local alternate = ns.Journey.Begin(T.F.FRIEND.guid, day, 12, spot.mapID)
ns.Journey.Append(alternate, "questEpisodes", { t = day + 110, questID = clue, cycle = 1,
    title = "The Ferry Ledger", state = "turnedIn", gameBuild = 69893 }, spot)
local withoutClue = Record(ending, 9, day + 120, "The Bell Clapper")
local learned = Record(clue, 10, day + 120, "The Ferry Ledger", 69893)
Eq(Plan(withoutClue).text, genericEnding, "another owner or a same-second event cannot establish earlier knowledge")
local withClue = Record(ending, 11, later + 40, "The Bell Clapper")
local candidate = Plan(withClue)
Eq(candidate.text, conclusion, "observations from a previous outing support the conclusion")
Eq(#candidate.claims[1].sources, 3, "the authored claim binds the anchor and both past hand-ins")
Eq(candidate.claims[1].arguments.passage, "arc:ferry:ending", "published claims identify the exact authored passage")

T.Section("the dated reading and Copy preserve one authored memory")
local original = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = original(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local function Copy()
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(later), "the recorded quest opens its dated outing")
    local page = ns.UI.JourneyPage()
    local action = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    action.action()
    return assert(mock.popups[#mock.popups].EditBox.text)
end

mock.now = later + 600 + ns.Sittings.GAP + 121
Diary.BookText.Settle(mock.now)
local copied = Copy()
Check(not copied:find(draftProse, 1, true), "Copy cannot publish the disabled manuscript")
local where = copied:find(conclusion, 1, true)
Check(where and not copied:find(conclusion, where + 1, true), "Copy prints the arc conclusion once")
Check(not copied:find(genericEnding, 1, true), "Copy omits the competing standalone entry")
local edition = Book.Get(owner, ("e:%.0f"):format(sitting.entryID))
Check(edition, "the normal dated writer settles the authored edition")
local published
for _, part in ipairs(edition.parts) do
    for _, block in ipairs(part.blocks) do
        for _, claim in ipairs(block.claims or {}) do
            if claim.arguments.passage == "arc:ferry:ending" then published = claim end
        end
    end
end
Check(published and #published.sources == 3, "the settled arc retains each exact evidence binding")
ns.QuestPassageData.passages[ending][1].prose = "I have a different story to tell about the bell."
Eq(Copy(), copied, "a later wording change leaves the settled diary intact")
Check(ns.History.EraseRevision(owner, ns.History.Ref(learned, "questEpisodes")), "the earlier clue is erased")
Eq(Plan(withClue).text, genericEnding, "an erased source cannot support a new version")
