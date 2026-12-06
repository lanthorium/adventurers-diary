-- World PvP (Features/WorldPvP/): kills by the user and by their group, the
-- user killed by a player, guessed and then corrected by the recap; the
-- timeline's lines, the profile's sentence and the foe's reunion card.

local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local DAY = T.DAY
local ns = T.Boot()

local SELF, HOSTILE, STRANGER = F.SELF, F.HOSTILE, F.STRANGER
local FOE = HOSTILE.guid

local recaps = {}
_G.C_DeathRecap = {
    GetRecapEvents = function(id) return recaps[id or "latest"] end,
}

local function Blow(source, name, at, spell)
    return { { sourceGUID = source, sourceName = name, destGUID = SELF.guid, timestamp = at,
        event = "SPELL_DAMAGE", spellName = spell, amount = 300, overkill = 12 } }
end

-- Every fight line on someone's profile, newest first.
local function Lines(guid)
    local lines = {}
    local function Walk(items)
        for _, item in ipairs(items) do
            if item.kind == "row" and item.row.type:find("^pvp_") then
                local _, text = ns.UI.DescribeItem(item, guid)
                lines[#lines + 1] = text
            end
            if item.all then Walk(item.all) end
        end
    end
    Walk(ns.Timeline.For(guid))
    return lines
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Together(row)
    local account = ns.UI.StoryText.For({ kind = "row", row = row, time = row.time }, FOE)
    return account and account.passage
end

T.BlankDiary()
ns._test.SettleGroup()
ns.Characters.Observe(STRANGER.guid, { first = "Bram", surname = "Redfen", level = 12 })
mock.now = 1792000000
mock.zone = "Hillsbrad Foothills"
mock.RunTimers()

--------------------------------------------------------------------------
Section("kills: yours and your group's")

-- A stranger you kill goes into the buffer, like any interaction.
mock.SetUnit("target", HOSTILE)
mock.fire("PARTY_KILL", SELF.guid, FOE)
Eq(T.Rows(FOE, "pvp_kill"), 1, "your kill was not written down")
Check(ns.Characters.Get(FOE), "the victim was not observed")
Eq(ns.Characters.Get(FOE).faction, "Alliance", "read off the target while it pointed at them")
local f = ns.Interactions.Fights(FOE)
Eq(f.kills, 1, "kills")
Eq(f.yours, 1, "your own kills")
local opponent = ns.Characters.FullName(FOE)
local ownRow = ns._test.LatestInteraction(FOE, "pvp_kill")
local ownBlow = Together(ownRow)
Check(ownBlow and ownBlow:find("I landed the killing blow on " .. opponent, 1, true),
    "the account describes the credited action: " .. tostring(ownBlow))
local originalPlace = ns.Locale.grammar.PLACE
ns.Locale.grammar.PLACE = { ["in"] = "im %s" }
Eq(Together(ownRow), ownBlow, "an English fallback also uses English place grammar")
local placeKey = "I landed the killing blow on %1$s %2$s.##zone"
local originalWords = rawget(ns.L, placeKey)
ns.L[placeKey] = "%2$s versetzte ich %1$s den Todesstoß."
Eq(Together(ownRow), "im Hillsbrad Foothills versetzte ich " .. opponent .. " den Todesstoß.",
    "an actual translation uses its own place grammar and argument order")
ns.L[placeKey], ns.Locale.grammar.PLACE = originalWords, originalPlace

-- A kill by someone in your group counts as well, and remembers whose blow.
ns.Diary.Add(STRANGER.guid, { source = "test" })
mock.groupSize = 2
mock.SetUnit("party1", STRANGER)
mock.fire("GROUP_ROSTER_UPDATE")
mock.now = mock.now + 600
mock.fire("PARTY_KILL", STRANGER.guid, FOE)
f = ns.Interactions.Fights(FOE)
Eq(f.kills, 2, "a group member's kill did not count")
Eq(f.yours, 1, "a group member's kill counted as yours")
local partyBlow = Together(ns._test.LatestInteraction(FOE, "pvp_kill"))
Eq(partyBlow, ns.Characters.FullName(STRANGER.guid) .. " landed the killing blow on " .. opponent .. ".",
    "the diary attributes the killing blow to the identified party member")

-- Not a fight: a kill by someone outside the group, a kill of a group
-- member, a creature, the user.
mock.fire("PARTY_KILL", F.PUG.guid, FOE)
mock.fire("PARTY_KILL", SELF.guid, STRANGER.guid)
mock.fire("PARTY_KILL", SELF.guid, "Creature-0-4620-1-6-2955-00002C5F0D")
mock.fire("PARTY_KILL", STRANGER.guid, SELF.guid)
Eq(ns.Interactions.Fights(FOE).kills, 2, "a kill by an outsider counted")
Eq(ns.Interactions.Fights(STRANGER.guid), nil, "killing a group member is a fight")

-- Battlegrounds and arenas are not the open world.
local isInInstance = _G.IsInInstance
_G.IsInInstance = function() return true, "pvp" end
mock.fire("PARTY_KILL", SELF.guid, FOE)
_G.IsInInstance = isInInstance
Eq(ns.Interactions.Fights(FOE).kills, 2, "a battleground kill counted")

mock.groupSize = 0
mock.SetUnit("party1", nil)
mock.fire("GROUP_ROSTER_UPDATE")

--------------------------------------------------------------------------
Section("a fatal self-sourced tick does not turn earlier damage into PvP")

local wetlandAt = mock.now + 600
ns.Journey.Begin(SELF.guid, wetlandAt - 1)
mock.now = wetlandAt
mock.SetUnit("target", HOSTILE)
mock.inCombat = true
mock.fire("PLAYER_DEAD")
recaps.latest = {
    { sourceGUID = FOE, sourceName = "Romulus", destGUID = SELF.guid, timestamp = wetlandAt - 3,
        event = "SWING_DAMAGE", causedDeath = false },
    { sourceGUID = "Creature-0-1-2-3-1023-00000001", sourceName = "Mottled Razormaw", destGUID = SELF.guid,
        timestamp = wetlandAt - 2, event = "SWING_DAMAGE", causedDeath = false },
    { sourceGUID = SELF.guid, sourceName = SELF.name[1], destGUID = SELF.guid, timestamp = wetlandAt - 0.3,
        event = "SPELL_PERIODIC_DAMAGE", causedDeath = true, spellName = "Foul Disease" },
}
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Eq(T.Rows(SELF.guid, "pvp_death"), 0, "the victim did not become a PvP opponent")
Eq(T.Rows(FOE, "pvp_death"), 0, "the earlier player hit did not become the lethal blow")
local record = ns.Deaths.History(SELF.guid, wetlandAt, wetlandAt + 1)[1]
Check(record and not record.killerGUID, "the recorded death has no player killer")
Eq(record.spell, "Foul Disease", "the fatal spell is retained")
Check(record.periodic, "the fatal hit was periodic damage")
Eq(record.prior.name, "Mottled Razormaw", "the earlier creature hit is retained as context")
for _, mark in ipairs(ns.Journey.Mine().marks) do
    Check(mark.kind ~= "fight" or mark.t ~= wetlandAt, "the death left no PvP route mark")
end

mock.now = mock.now + 600
local obscured = F.Like(HOSTILE, { guid = mock.secret(FOE) })
mock.SetUnit("target", obscured)
mock.inCombat = true
mock.fire("PLAYER_DEAD")
local routeDeaths = ns.Journey.Mine().deaths
Check(not routeDeaths[#routeDeaths].name, "a visible name with a secret GUID does not establish a killer")
recaps.latest = Blow(SELF.guid, nil, mock.now, "Foul Disease")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")

Section("a player death is attributed only after the recap identifies the fatal blow")

-- Targeting a player supplies no evidence that they landed the killing blow.
mock.now = mock.now + 600
mock.inCombat = true
mock.SetUnit("target", HOSTILE)
mock.fire("PLAYER_DEAD")
Eq(T.Rows(FOE, "pvp_death"), 0, "the target alone creates no player death")

-- The recap agrees: confirmed, with the spell.
recaps.latest = Blow(FOE, "Romulus", mock.now, "Ambush")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
local row = ns._test.LatestInteraction(FOE, "pvp_death")
Eq(row.context.probable, nil, "the recap records the confirmed opponent")
Eq(row.context.spell, "Ambush", "the killing spell")
Eq(ns.Interactions.Fights(FOE).deaths, 1, "deaths")
local confirmedDeath = Together(row)
Check(confirmedDeath and confirmedDeath:find(opponent .. " killed me with Ambush", 1, true),
    "the account names the spell from the matching recap: " .. tostring(confirmedDeath))

-- The recap names somebody else: the death moves to them.
local OTHER = F.STRANGER2.guid
mock.now = mock.now + 600
mock.inCombat = true
mock.fire("PLAYER_DEAD")
Eq(ns.Interactions.Fights(FOE).deaths, 1, "a second target alone does not affect the score")
recaps.latest = Blow(OTHER, "Tullus", mock.now, "Fireball")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Eq(ns.Interactions.Fights(FOE).deaths, 1, "the wrong guess was kept")
Eq(ns.Interactions.Fights(OTHER).deaths, 1, "the death did not move to the recap's killer")

-- The recap names a creature: no player killed you, and the guess goes.
mock.now = mock.now + 600
mock.inCombat = true
mock.fire("PLAYER_DEAD")
recaps.latest = Blow("Creature-0-4620-1-6-2955-00002C5F0D", "Plainstrider", mock.now)
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Eq(ns.Interactions.Fights(FOE).deaths, 1, "a creature's kill stayed on the guessed player")

-- No guess at the moment, but the recap names a player: written down then.
mock.SetUnit("target", nil)
mock.now = mock.now + 600
mock.fire("PLAYER_DEAD")
recaps.latest = { { sourceGUID = FOE, sourceName = "Romulus", destGUID = SELF.guid, timestamp = mock.now - 1,
    event = "SWING_DAMAGE", amount = 40 } }
mock.fire("PLAYER_REGEN_ENABLED")
Eq(ns.Interactions.Fights(FOE).deaths, 1, "an unmarked hit is insufficient evidence of a player kill")
recaps.latest = Blow(FOE, "Romulus", mock.now, "Backstab")
mock.fire("PLAYER_REGEN_ENABLED")
Eq(ns.Interactions.Fights(FOE).deaths, 2, "a recap-only player kill was lost")

-- The ganker is offered for the diary (flow 5), in words.
local offered
for _, c in ipairs(ns.Candidates()) do
    if c.guid == FOE then offered = c end
end
Check(offered, "the foe who killed you is not offered for the diary")
Eq(offered and offered.why, "they killed you", "why the foe is offered")

--------------------------------------------------------------------------
Section("the stranger's fights come along into the diary")

Check(not ns.Diary.IsDiary(FOE), "the foe is a stranger so far")
ns.Diary.Add(FOE, { source = "test", tags = { "foe" } })
local lines = Lines(FOE)
Eq(#lines, 4, "fight lines on the profile: " .. table.concat(lines, " | "))
Eq(lines[4], "You killed Romulus in Hillsbrad Foothills", "your kill")
Eq(lines[3], "Your group killed Romulus in Hillsbrad Foothills (Bram's killing blow)", "the group's kill")
Eq(lines[2], "Romulus killed you with Ambush in Hillsbrad Foothills", "a confirmed death")
Eq(lines[1], "Romulus killed you with Backstab in Hillsbrad Foothills", "a death from the recap alone")

-- The profile's story says the score.
Eq(ns.UI.Format.FightsText(ns.Interactions.Fights(FOE)), "You and your group have killed them twice and they've killed you twice.",
    "the profile's sentence")
Eq(ns.UI.Format.FightsText({ kills = 1, yours = 0, deaths = 0 }), "Your group has killed them once.", "the group alone")
Eq(ns.UI.Format.FightsText({ kills = 0, yours = 0, deaths = 3 }), "They've killed you 3 times.", "deaths alone")

--------------------------------------------------------------------------
Section("the foe's reunion card")

local toast
local function Story()
    local parts = {}
    for _, fs in ipairs(toast.lines) do
        if fs:IsShown() then parts[#parts + 1] = fs:GetText() end
    end
    return Plain(table.concat(parts, " "))
end

-- Bram's card from joining the group earlier goes first.
for _ = 1, 10 do mock.RunTimers() end
Eq(ns.UI.ReunionShowing(), nil, "an earlier card is still up")

mock.now = mock.now + DAY
wipe(ns.db.meta.greeted)
ns.UI.Reunion(FOE, "nearby")
toast = _G.AdventurersDiaryToastFrame
Check(toast:IsShown(), "no toast for the foe")
Eq(Story(), "You've killed them twice, they've killed you twice. Last fight yesterday.",
    "the foe's card tells the score (the place dropped to fit)")
mock.RunTimers()

-- A foe never fought.
ns.Diary.Add(F.FRIEND.guid, { source = "test", tags = { "foe" } })
wipe(ns.db.meta.greeted)
ns.UI.Reunion(F.FRIEND.guid, "nearby")
Eq(Story(), "No blood between you yet.", "a foe never fought")
mock.RunTimers()

-- Avoid is not about PvP: the ordinary story.
ns.Diary.Get(FOE).tags = { "avoid" }
ns.Touch()
wipe(ns.db.meta.greeted)
ns.UI.Reunion(FOE, "nearby")
Check(not Story():find("killed"), "an avoid card told the score: " .. Story())
mock.RunTimers()

--------------------------------------------------------------------------
Section("forgetting takes the fights")

ns.Characters.Forget(FOE)
Eq(ns.Interactions.Fights(FOE), nil, "a forgotten foe's fights were kept")

--------------------------------------------------------------------------
Section("the core's hooks: Rows' `fight` flag and the death messages")

-- Core counts and indexes fights by the flag, never by the kinds' names.
Eq(ns.Rows.Get("pvp_kill").fight, "kill", "pvp_kill's flag")
Eq(ns.Rows.Get("pvp_death").fight, "death", "pvp_death's flag")
ns.Rows.Register("scrap_fight", { fight = "kill" })
local SCRAP = F.STRANGER2.guid
local scrap = ns.Interactions.Add(SCRAP, "scrap_fight", { context = { by = STRANGER.guid } })
ns.Journey.Begin(SELF.guid, mock.now)
local scrapMark = ns.Journey.Fought("won", SCRAP, scrap)
Eq(ns.Interactions.Fights(SCRAP).kills, 1, "a kind with the flag counted as a fight")
Eq(ns.Interactions.Fights(SCRAP).yours, 0, "context.by read as the group's blow")
Eq(ns.Journey.FightWho(scrapMark, ns.Journey.FightIndex()), SCRAP, "a kind with the flag links to its mark")
ns.Interactions.Remove(SCRAP, scrap)

-- Deaths tells the user's own death as SD_YOU_DIED, then SD_DEATH_RECAP
-- with the same table, and knows nothing of fights.
local told = {}
local function Heard(event, death, killer) told[#told + 1] = { event = event, death = death, killer = killer } end
ns.On("SD_YOU_DIED", Heard)
ns.On("SD_DEATH_RECAP", Heard)
mock.now = mock.now + 600
mock.inCombat = true
mock.SetUnit("target", HOSTILE)
mock.fire("PLAYER_DEAD")
Eq(#told, 1, "the death was not told at the moment")
Eq(told[1] and told[1].death.guess.guid, FOE, "the guess told")
Eq(told[1] and told[1].death.time, mock.now, "the death's time told")
recaps.latest = Blow(FOE, "Romulus", mock.now, "Ambush")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Eq(#told, 2, "the recap was not told")
Check(told[2] and told[2].death == told[1].death, "the recap told another death's table")
Eq(told[2] and told[2].killer.guid, FOE, "the recap's killer told")
ns.Off("SD_YOU_DIED", Heard)
ns.Off("SD_DEATH_RECAP", Heard)

--------------------------------------------------------------------------
Section("same-second fights resolve to their own opponents")

ns.ShareDiary(true)
ns.InitDB()
local J, Text = ns.Journey, ns.UI.JourneyText
J.Begin(SELF.guid, mock.now)
local function Kill(who)
    mock.SetUnit("target", who)
    mock.fire("PARTY_KILL", ns.ownGUID, who.guid)
    local route = J.Mine()
    return route.marks[#route.marks]
end

local first, second = Kill(HOSTILE), Kill(F.STRANGER2)
local alt = F.FRIEND.guid
ns.ownGUID = alt
J.Begin(alt, mock.now)
local third = Kill(STRANGER)
ns.ownGUID = SELF.guid
Eq(first.t, second.t, "the two fights happened in the same second")
Eq(first.t, third.t, "the other author's fight happened in the same second")
local index = J.FightIndex()
Eq(Text.Fight(first, index), "beat Romulus Lupa", "the first stranger's prose")
Eq(J.FightWho(second, index), OTHER, "the second stranger's destination")
Eq(J.FightWho(third, index), STRANGER.guid, "the other author's destination")
Eq(first.guid, nil, "the stranger's identity stays in the interaction buffer")

local route = J.Mine()
local scope = ns.JourneyRecap.Gather(route, first.t, first.t + 1, ns.JourneyRecap.Context(SELF.guid, mock.now), nil, true)
scope.kind, scope.fights = "day", { first }
local function QuietCopy(phases)
    phases = phases or { scope }
    local plan = Text.PlanOuting(scope, route, phases, nil, mock.now, index)
    local lines = {}
    for _, phase in ipairs(phases) do
        for _, line in ipairs(Text.OutingStory(phase, mock.now, index, plan).lines) do lines[#lines + 1] = line end
    end
    return table.concat(lines, "\n")
end
Check(QuietCopy():find("I beat Romulus Lupa", 1, true), "a quiet live passage leads with its linked opponent")
scope.forEdition = true
local sealable = QuietCopy()
Check(sealable:find("I was on the winning side of a fight", 1, true) and not sealable:find("Romulus", 1, true),
    "the sealed account can keep the result without extending the stranger's name retention")

mock.now = mock.now + 30
mock.mapID, mock.zone, mock.subZone = 1436, "Westfall", "Sentinel Hill"
mock.mapNames[1436] = "Westfall"
local located = Kill(HOSTILE)
scope = ns.JourneyRecap.Gather(route, located.t - 20, located.t + 1,
    ns.JourneyRecap.Context(SELF.guid, mock.now), nil, true)
scope.kind, scope.fights = "day", { located }
index = J.FightIndex()
local placed = QuietCopy()
Check(placed:find("I beat Romulus Lupa at Sentinel Hill.", 1, true),
    "the reader learns where a quiet fight happened without needing its Details: " .. placed)
scope.restedLogins = { { t = scope.from, mapID = 1436, zone = "Westfall", subZone = "Sentinel Hill" } }
local alreadyPlaced = QuietCopy()
Check(alreadyPlaced:find("I beat Romulus Lupa.", 1, true) and select(2, alreadyPlaced:gsub("Sentinel Hill", "")) == 1,
    "the fight reuses the place established by the preceding prose: " .. alreadyPlaced)
local ctx = ns.JourneyRecap.Context(SELF.guid, mock.now)
local opening = ns.JourneyRecap.Gather(route, scope.from, located.t, ctx, nil, true)
local combat = ns.JourneyRecap.Gather(route, located.t, scope.to, ctx, nil, true)
opening.kind, opening.restedLogins, combat.kind = "day", scope.restedLogins, "day"
local twoPassages = QuietCopy({ opening, combat })
Check(twoPassages:find("I beat Romulus Lupa.", 1, true) and select(2, twoPassages:gsub("Sentinel Hill", "")) == 1,
    "a preceding passage can establish the same place: " .. twoPassages)
scope.restedLogins[1].subZone = "Moonbrook"
Check(QuietCopy():find("I beat Romulus Lupa at Sentinel Hill.", 1, true),
    "a different named stop does not establish the fight's landmark")
located.subZone = nil
scope.restedLogins, scope.stops = {}, { { seconds = 21, seg = { kind = "stop", mapID = 1436, subZone = "Sentinel Hill",
    from = scope.from, to = scope.to, seconds = scope.to - scope.from, act = {} } } }
Check(QuietCopy():find("I beat Romulus Lupa at Sentinel Hill.", 1, true),
    "an older fight can use a matching stop that actually covers it")
scope.stops[1].seg.from = located.t + 1
Check(QuietCopy():find("I beat Romulus Lupa in Westfall.", 1, true),
    "a subsequent stop cannot supply a landmark for the earlier fight")

Section("a wary diary keeps the person responsible for a confirmed loss in view")
mock.now = mock.now + 30
local loss = ns.WorldPvP.Died({ source = "recap", player = true, guid = FOE }, mock.now, ns.Where())
scope = ns.JourneyRecap.Gather(route, loss.mark.t, loss.mark.t + 1, ns.JourneyRecap.Context(SELF.guid, mock.now), nil, true)
scope.kind, scope.fights = "day", { loss.mark }
index = J.FightIndex()
local CopyOuting = dofile("tests/fixtures/WetlandsCopy.lua").Copy
ns.Diary.Add(FOE, { quiet = true })
local neutralLoss = CopyOuting(ns, loss.mark.t, false)
ns.Diary.AddTag(FOE, "avoid")
local waryLoss = CopyOuting(ns, loss.mark.t, false)
Check(waryLoss:find("Romulus Lupa killed me", 1, true), "the quiet reading includes the confirmed loss: " .. waryLoss)
Check(not neutralLoss:find("Romulus Lupa killed me", 1, true), "the same record without a preset has its usual emphasis")
local expandedLoss = CopyOuting(ns, loss.mark.t, true)
Check(expandedLoss:find("I beat Romulus Lupa in Westfall.", 1, true), "the earlier win remains in expanded Copy")
loss.row.context.probable = true
Check(not QuietCopy():find("Romulus Lupa killed me", 1, true), "the preset cannot confirm an uncertain death")
loss.row.context.probable = nil

Section("a preset can inform a rewrite of a settled passage")
do
    local Diary, Book = ns.UI.YourDiary, ns.PublishedBook
    local previousTime, previousSittings = mock.now, route.sittings
    local sitting = { from = Book.StartedAt(), to = loss.mark.t + 30,
        id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    route.sittings = ns.Sittings.Lines({ sitting })
    J.Touch()
    mock.now = sitting.to + ns.Sittings.GAP + 120
    Diary.BookText.Settle(mock.now)
    local sealed = CopyOuting(ns, loss.mark.t, false)
    Check(sealed:find("Romulus Lupa killed me in Westfall.", 1, true), "settlement keeps the supported loss")

    ns.Diary.RemoveTag(FOE, "avoid")
    local reread, page = CopyOuting(ns, loss.mark.t, false)
    Eq(reread, sealed, "removing the tag leaves the published words in place")
    local proposal = assert(Diary.BookRewritePreview(page, page.recap.entries[page.open]))
    Check(not proposal.initial and proposal.after:find("I beat Romulus Lupa in Westfall.", 1, true),
        "rewriting a published passage uses the current preset")
    Check(Diary.BookRewriteAccept(proposal), "accept the reviewed wording")
    local rewritten, rewrittenPage = CopyOuting(ns, loss.mark.t, false)
    Check(rewritten:find("I beat Romulus Lupa in Westfall.", 1, true), "Copy reflects the approved rewrite")
    Check(Diary.BookRewriteUndo(rewrittenPage, rewrittenPage.recap.entries[rewrittenPage.open]), "restore the original words")
    Eq(CopyOuting(ns, loss.mark.t, false), sealed, "undo recovers the original passage")

    local ref = assert(ns.History.RefFor(SELF.guid, loss.mark))
    ns.Diary.AddTag(FOE, "avoid")
    J.Refight(route, loss.mark, false)
    Check(ns.History.EraseRevision(SELF.guid, ref), "erase the fight's underlying evidence")
    local repaired = CopyOuting(ns, loss.mark.t, true)
    Check(not repaired:find("Romulus Lupa killed me", 1, true) and repaired:find("in Mulgore.", 1, true),
        "factual repair drops the unsupported loss and preserves independent fight details")
    mock.now, route.sittings = previousTime, previousSittings
    J.Touch()
end

ns.Characters.Forget(FOE)
ns.InitDB()
index = J.FightIndex()
Eq(J.FightWho(first, index), nil, "a forgotten foe stays anonymous after reopening the diary")
Eq(J.FightWho(second, index), OTHER, "the other same-second fight keeps its link")
Eq(J.FightWho({ t = second.t, outcome = "won" }, index), nil,
    "an older anonymous mark cannot borrow a fight at the same time")

local death1 = ns.WorldPvP.Died({ source = "recap", player = true, guid = OTHER, spell = "Ambush" }, mock.now, ns.Where())
local death2 = ns.WorldPvP.Died({ source = "recap", player = true, guid = OTHER, spell = "Backstab" }, mock.now, ns.Where())
Eq(J.FightSpell(death1.mark, OTHER), "Ambush", "the first death reads its own spell")
Eq(J.FightSpell(death2.mark, OTHER), "Backstab", "the second death reads its own spell")

--------------------------------------------------------------------------
Section("deleting history while death attribution is pending")

local function PendingDeath(target)
    mock.now = mock.now + 600
    recaps.latest = nil
    mock.SetUnit("target", target)
    mock.inCombat = true
    mock.fire("PLAYER_DEAD")
    Eq(ns._test.DeathsPending(), 1, "the death is waiting on its recap")
    return mock.now
end

local function FinishDeath(guid, name, at)
    recaps.latest = Blow(guid, name, at, "Ambush")
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
end

local oldDeath = PendingDeath(nil)
ns.WipeData()
Eq(ns._test.DeathsPending(), 0, "deleting everything discards pending deaths")
FinishDeath(FOE, "Romulus", oldDeath)
Eq(J.Mine(), nil, "a recap cannot recreate a deleted route")
mock.now = mock.now + 3
mock.RunTimers()
Eq(T.Rows(FOE, "pvp_death"), 0, "a recap cannot recreate a deleted PvP row")
Eq(ns.Characters.Get(FOE), nil, "a recap cannot recreate a deleted character")

local newDeath = PendingDeath(nil)
FinishDeath(FOE, "Romulus", newDeath)
Eq(T.Rows(FOE, "pvp_death"), 1, "a new death can still be attributed")

local forgottenDeath = PendingDeath(HOSTILE)
ns.Characters.Forget(FOE)
FinishDeath(FOE, "Romulus", forgottenDeath)
Eq(T.Rows(FOE, "pvp_death"), 0, "a matching late recap cannot restore a forgotten opponent")
FinishDeath(OTHER, "Tullus", forgottenDeath)
Eq(T.Rows(FOE, "pvp_death"), 0, "a changed killer leaves the forgotten opponent erased")
Eq(T.Rows(OTHER, "pvp_death"), 1, "a late recap can still identify another opponent")

Section("an old diary clears the unsupported attribution and preserves the death")
local legacyAt = mock.now + 600
ns.Journey.Begin(SELF.guid, legacyAt - 1)
local legacyDeath = ns.Deaths.RecordOwn(legacyAt, ns.Where(), "world")
legacyDeath.killerGUID, legacyDeath.spell, legacyDeath.periodic = SELF.guid, "Foul Disease", true
legacyDeath.prior = { npcID = 1023, name = "Mottled Razormaw", t = legacyAt - 7 }
ns.History.RecordRevision(SELF.guid, legacyDeath, "deathHistory")
local function LegacyFight(guid, at, context)
    local legacyRow = ns.Interactions.Add(guid, "pvp_death", { time = at, context = context, session = false })
    local mark = ns.Journey.Fought("lost", guid, legacyRow, ns.Where())
    ns.History.RecordRevision(SELF.guid, mark, "marks")
    return mark.diaryRecordID
end
local selfMark = LegacyFight(SELF.guid, legacyAt, { spell = "Foul Disease" })
local guessMark = LegacyFight(FOE, legacyAt + 1, { probable = true })
local otherMark = LegacyFight(OTHER, legacyAt, { spell = "Ambush" })
local outing = ns.Sessions.New({ source = "group", startedAt = legacyAt - 10, endedAt = legacyAt + 10,
    deathLog = {
        { guid = SELF.guid, time = legacyAt, killer = { source = "recap", guid = SELF.guid, player = true,
            name = SELF.name[1], spell = "Foul Disease", prior = legacyDeath.prior } },
        { guid = SELF.guid, time = legacyAt + 1, killer = { source = "target", guid = FOE, player = true } },
        { guid = SELF.guid, time = legacyAt + 2, killer = { source = "recap", guid = OTHER, player = true } },
    },
})
local legacyBook = ns.diaryShared and AdventurersDiaryDB.shared or AdventurersDiaryCharDB.data
local deathRef, markRef = "d:" .. legacyDeath.id, "r:" .. selfMark
local priorFacts = legacyBook.graph.revisions.historyRevisions.owners[SELF.guid].facts
Check(priorFacts[deathRef].versions[#priorFacts[deathRef].versions].state.record.killerGUID == SELF.guid,
    "the earlier death revision also kept the error")
Check(priorFacts[markRef].versions[1].state.record.kind == "fight", "the earlier fight mark was indexed")
legacyBook.schema = 19
ns.InitDB()
Check(not ns.dbReadOnly, "the older diary opened")
local repaired = ns.Deaths.History(SELF.guid, legacyAt, legacyAt + 1)[1]
Check(repaired and not repaired.killerGUID, "the self-killer was cleared")
Eq(repaired.id, legacyDeath.id, "the actual death kept its identity")
Eq(repaired.spell, "Foul Disease", "the fatal spell remains recorded")
Eq(repaired.prior.name, "Mottled Razormaw", "the earlier creature hit remains context")
local savedLog = ns.history.sessions[outing.id].deathLog
Check(savedLog[1].killer and not savedLog[1].killer.guid and not savedLog[1].killer.name,
    "the saved session records the spell without assigning a killer")
Eq(savedLog[1].killer.spell, "Foul Disease", "the session still has the fatal spell")
Eq(savedLog[2].killer, nil, "a player target was not carried over as a killer")
Eq(savedLog[3].killer.guid, OTHER, "a confirmed session opponent remained attributed")
Eq(T.Rows(SELF.guid, "pvp_death"), 0, "no self PvP row survives the migration")
Eq(T.Rows(FOE, "pvp_death"), 0, "no guessed PvP row survives the migration")
local marksByID = {}
for _, mark in ipairs(ns.Journey.For(SELF.guid).marks) do marksByID[mark.diaryRecordID] = mark end
Check(not marksByID[selfMark] and not marksByID[guessMark], "unsupported PvP route marks were removed")
Eq(ns.Journey.FightWho(marksByID[otherMark], ns.Journey.FightIndex()), OTHER,
    "the same-second fight with a confirmed opponent was preserved")
local repairedFacts = ns.history.historyRevisions.owners[SELF.guid].facts
for _, version in ipairs(repairedFacts[deathRef].versions) do
    Check(not version.state.record.killerGUID, "the earlier death revision no longer attributes a self-kill")
end
Check(repairedFacts[markRef].redacted, "the historical version of the false fight is also blocked")
Check(not repairedFacts["r:" .. otherMark].redacted, "the confirmed fight revision was preserved")

Section("an interrupted cast survives as a PvP contact without an invented result")
do
    local route = assert(ns.Journey.Kept())
    mock.now = mock.now + 300
    mock.fire("PLAYER_REGEN_DISABLED")
    local seen = ns.WorldPvP.ObserveContact and ns.WorldPvP.ObserveContact(FOE, {
        action = "interrupt", direction = "incoming", time = ns.Now(), spellID = 8004,
    })
    Check(seen, "an attributed hostile action is accepted")
    mock.now = mock.now + 4
    mock.fire("PLAYER_REGEN_ENABLED")
    mock.RunTimers()
    local contacts = ns.Journey.List(route, "pvpContacts")
    local contact = contacts[#contacts]
    Check(contact and contact.guid == FOE and contact.incomingInterrupt and contact.survived,
        "the attack and the observed survival live on the attacker's contact")
    Eq(T.Rows(FOE, "pvp_kill"), 0, "surviving does not grant a kill")
    Eq(T.Rows(FOE, "pvp_death"), 0, "surviving does not grant a death")

    mock.now = mock.now + 30
    mock.fire("PLAYER_REGEN_DISABLED")
    Check(ns.WorldPvP.ObserveContact(FOE, { action = "interrupt", direction = "incoming", time = ns.Now() }))
    ns.ForgetEverywhere(FOE)
    mock.now = mock.now + 4
    mock.fire("PLAYER_REGEN_ENABLED")
    mock.RunTimers()
    Eq(#ns.Journey.List(route, "pvpContacts"), 0, "a pending contact cannot restore a forgotten player")
end

Section("native personal kill and death recap can retain the same encounter")
do
    mock.now = mock.now + 300
    mock.inCombat = true
    mock.SetUnit("target", HOSTILE)
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.fire("PARTY_KILL", SELF.guid, FOE)
    mock.now = mock.now + 1
    mock.fire("PLAYER_DEAD")
    recaps.latest = Blow(FOE, "Romulus", mock.now, "Ambush")
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    local route = assert(ns.Journey.Kept())
    local rows = {}
    for _, mark in ipairs(route.marks) do
        if mark.encounterID and mark.t >= mock.now - 1 then rows[#rows + 1] = mark end
    end
    Eq(#rows, 2, "both confirmed outcomes link to the observed combat window")
    Check(ns.WorldPvP.MutualOutcome(route, rows[1], rows[2], FOE),
        "the kill and the fatal recap identify the same opponent and encounter")
end
