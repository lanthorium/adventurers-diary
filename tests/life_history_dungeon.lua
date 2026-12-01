-- Replay the current instance collector through the development reader's
-- source adapter. Every name below belongs to a fixture, not a saved diary.
local T = ...
local Check, Eq, Section = T.Check, T.Eq, T.Section
local ns = T.Boot()
local I, H = ns.Instances, ns.LifeHistory
local owner, bram, reed = ns.ownGUID, T.F.STRANGER.guid, T.F.PUG.guid
local elsewhere = T.F.GARRICK.guid
local start = ns.Now() - 300
local info = { instanceID = 43, name = "Wailing Caverns", instanceType = "party", difficultyID = 1 }
local loot = "|cffffffff|Hitem:12345:0:0:0|h[Reedwoven Hood]|h|r"
local keepsake = "|cffffffff|Hitem:12346:0:0:0|h[Copper Pin]|h|r"

local function ForVisit(book, visit, character)
    local id = character .. "/run:" .. visit.id
    return H.Select(book, "adventure", id)[1]
end

local function Has(list, value)
    for _, other in ipairs(list) do if other == value then return true end end
    return false
end

local function Passage(document)
    local lines = {}
    for i, block in ipairs(document.blocks) do lines[i] = block.text end
    return table.concat(lines, " ")
end

local function Attempts(doc)
    local result = {}
    for _, fact in ipairs(doc.facts) do
        if fact.kind == "dungeon-attempt" then result[#result + 1] = fact end
    end
    return result
end

Section("all retained developments in one dungeon visit")
ns.Characters.Observe(bram, { first = "Bram", surname = "Redfen" })
ns.Characters.Observe(reed, { first = "Reed", surname = "Stones" })
local visit = I.Enter(info, start)
I.Roster({ [bram] = true }, true, start)
I.Pull(989001, "Cave Sentinel", false, start + 5)
I.Death(bram, { source = "target", name = "Speculative Cause" }, start + 10)
I.Death(owner, { source = "recap", name = "Cave Sentinel" }, start + 10)
I.PullEnd(989001, "Cave Sentinel", "failure", false, "encounter", false, start + 15)
I.Pull(989001, "Cave Sentinel", false, start + 25)
I.PullEnd(989001, "Cave Sentinel", "failure", false, "encounter", false, start + 35)
I.Roster({ [reed] = true }, true, start + 40)
I.Leave(start + 50, true)
Eq(I.Enter(info, start + 75), visit, "the return with an observation gap belongs to the same visit")
Eq(visit.endedAt, start + 50, "an active reopened visit can still carry its previous exit time")

local winner = I.Pull(989001, "Cave Sentinel", false, start + 85)
I.PullEnd(989001, "Cave Sentinel", "success", false, "encounter", false, start + 95, winner)
I.Loot(reed, loot, start + 105)
I.Roll("synthetic-roll:1", keepsake, { guid = owner, won = true }, start + 108)
I.Pull(nil, nil, true, start + 120)
I.PullEnd(nil, nil, "unknown", true, "encounter", false, start + 125)
I.Pull(989002, "Quiet Warden", false, start + 140)
visit.deaths = 61

local other = I.New({ me = elsewhere, name = "Foreign Cave", instanceID = 43,
    startedAt = start + 110, endedAt = start + 190, members = { { guid = owner, first = "Observer" } } })
Check(ns.JournalMemories.SetEncounterNote(owner, { ref = "run:" .. visit.id, at = start },
    "I kept a note about the mine."), "the normal run link stores authored writing")
local book = H.Build(owner)
local doc = ForVisit(book, visit, owner)
Check(doc, "the owned visit produces a document")
Check(not ForVisit(book, other, elsewhere), "membership alone cannot import another character’s history")
Eq(H.Build(elsewhere).documents[1].id, elsewhere .. "/run:" .. other.id, "the observing owner can read their own visit")
local attempts = Attempts(doc)
Eq(#attempts, 5, "five recorded attempts survive together")
for i, outcome in ipairs({ "failure", "failure", "success", "unknown", "open" }) do
    Eq(attempts[i].data.outcome, outcome, "outcomes stay distinct and chronological")
end
local text = Passage(doc)
Check(text:find("I kept a note about the mine.", 1, true), "the saved run note belongs to its canonical visit")
Check(text:find("The attempt on Cave Sentinel ended without success.", 1, true), "the failed attempt is written")
local _, failures = text:gsub("ended without success", "")
Eq(failures, 2, "the later victory does not displace either failure")
Eq(attempts[2].data.earlierFailure, attempts[1].id, "the second attempt keeps its observed predecessor")
Eq(attempts[3].data.earlierFailure, attempts[2].id, "the victory can recall the preceding failed attempt")
Check(text:find("Bram Redfen died.", 1, true) and not text:find("Speculative Cause", 1, true),
    "a death remains without naming a guessed cause")
Check(text:find("I died to Cave Sentinel.", 1, true), "the recap can establish the cause of an observed death")
Check(text:find("Bram Redfen was no longer in the group.", 1, true), "the complete roster established the departure")
Check(text:find("Reed Stones was in the group by this point.", 1, true), "the later roster names their replacement")
Check(text:find("I went outside.", 1, true) and text:find("I went back inside.", 1, true),
    "the exit and return are visible together")
Check(not text:find("repair", 1, true), "leaving the instance establishes no reason")
Check(text:find("Reed Stones received Reedwoven Hood.", 1, true), "loot is attributed to the observed recipient")
Check(text:find("I won the roll for Copper Pin.", 1, true), "a roll win remains distinct from receiving an item")
Check(text:find("individual deaths", 1, true), "a death-count gap is visible")
Check(text:find("The visit remains open in the diary.", 1, true), "an open visit has no invented outcome")
Check(not text:find("wiped", 1, true), "individual deaths do not establish a wipe")
local byPerson = H.Select(book, "person", reed)
local byKeep = H.Select(book, "keepsake", 12345)
local byDate = H.Select(book, "date", ns.DayStart(start))
Check(Has(byPerson, doc) and Has(byKeep, doc) and Has(byDate, doc), "the person, item and date views open this same document")
local place = next(doc.places)
Check(place and Has(H.Select(book, "place", place), doc), "the observed instance can also index its adventure by place")

Section("refreshing after one companion is forgotten keeps other anchors")
local ownDeath
for _, fact in ipairs(doc.facts) do
    local coverage = doc.coverage[fact.id]
    Check(coverage and coverage.mode == "main" and coverage.blockID, "every accepted fact has a visible destination")
    if fact.kind == "dungeon-death" and fact.data.own then ownDeath = coverage.blockID end
end
local marker = ns.db.meta.nextVisitId
I.Forget(bram)
book = H.Build(owner)
doc = ForVisit(book, visit, owner)
Check(not Has(H.Select(book, "person", bram), doc), "the forgotten companion is absent from the fresh person index")
Check(not Passage(doc):find("Bram Redfen", 1, true), "forgotten names do not survive in newly projected text")
local anchors = {}
for _, block in ipairs(doc.blocks) do anchors[block.id] = block end
Check(ownDeath and anchors[ownDeath], "the owner's simultaneous death anchor survives a shifted saved array")
Eq(ns.db.meta.nextVisitId, marker, "reading does not allocate visits")

Section("a legacy stop with no result stays unknown even after a quiet end")
local legacy = I.New({ name = "A Old Tunnel", startedAt = start - 300, endedAt = start - 200,
    pulls = { { id = 42, name = "Tunnel Warden", start = start - 290, stop = start - 250 } } })
local old = ForVisit(H.Build(owner), legacy, owner)
local oldText = Passage(old)
Check(oldText:find("The diary has no result for the attempt on Tunnel Warden.", 1, true),
    "a legacy stop without a confirmed kill or failure is unresolved")
Check(not oldText:find("remains open", 1, true), "a closed legacy visit is not displayed as still open")
