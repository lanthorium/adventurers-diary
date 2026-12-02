local T = ...
local ns = T.Boot()
local mock, Check, Eq, Section = T.mock, T.Check, T.Eq, T.Section
local Pulls, Journey = ns.BadPulls, ns.Journey
local player = T.F.SELF
local pet = { guid = "Pet-0-1-1-1-102-000101", name = { "Fern" }, isPlayer = false }
local owned = { guid = "Creature-0-1-1-1-103-000102", name = { "Ward Totem" }, isPlayer = false, owned = true }
local foreign = { guid = "Creature-0-1-1-1-103-000103", name = { "Ward Totem" }, isPlayer = false }
local guidFromUnit = _G.UnitGUID

_G.UnitGUID = function(unit)
    local def = mock.units[unit]
    if def and def.secretGUID then return mock.secret(def.guid) end
    return guidFromUnit(unit)
end

_G.UnitIsUnit = function(one, other)
    local a, b = mock.units[one], mock.units[other]
    return a ~= nil and b ~= nil and a.guid == b.guid
end
_G.UnitAffectingCombat = function(unit)
    if unit == "player" then return mock.inCombat end
    local def = mock.units[unit]
    return def and def.combat
end
_G.UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return mock.secretDeath and mock.secret(false) or mock.dead or mock.ghost end
    local def = mock.units[unit]
    return def and def.dead or false
end
_G.UnitIsOwnerOrControllerOfUnit = function(owner, unit)
    local def = mock.units[unit]
    return owner == "player" and def and def.owned
end
_G.GetTotemInfo = function(slot)
    if slot == 1 then return true, "Ward Totem", mock.secret(1), mock.secret(60) end
    return false
end

local function Creature(i, engaged, target)
    local unit = "nameplate" .. i
    mock.SetUnit(unit, {
        name = { "Field Gnoll " .. i },
        guid = ("Creature-0-1-1-1-9381-%06d"):format(i),
        combat = engaged, hostile = true, isPlayer = false,
    })
    mock.SetUnit(unit .. "target", target or player)
end

local function Fresh()
    mock.ClearUnits()
    mock.RunTimers()
    T.BlankDiary()
    ns.db.journey = {}
    mock.SetUnit("player", player)
    mock.SetUnit("pet", pet)
    mock.now = mock.now + 20
    mock.inCombat, mock.dead, mock.ghost, mock.feigning = false, false, false, false
    mock.secretDeath = nil
    mock.world = nil
    mock.inInstance, mock.instanceType = false, "none"
    mock.health, mock.healthMax = 100, 100
    return Journey.Begin(ns.ownGUID, mock.now, 15, mock.mapID)
end

local function Start()
    mock.inCombat = true
    mock.fire("PLAYER_REGEN_DISABLED")
    return mock.now
end

local function Step()
    mock.now = mock.now + 1
    mock.RunTimers()
end

local function Stop(awaitDeath)
    mock.inCombat = false
    mock.fire("PLAYER_REGEN_ENABLED")
    if not awaitDeath then mock.RunTimers() end
end

local function Died()
    mock.dead = true
    Stop(true)
    mock.fire("PLAYER_DEAD")
    mock.RunTimers()
end

local function Entry(j, from)
    return ns.JourneyRecap.Gather(j, from, mock.now + 1, { sessions = {}, notes = {}, visits = {} }, nil, true)
end

Section("a pet is the target of a proven extra before a death")
local j = Fresh()
Creature(1, true)
Creature(2, false, pet)
local from = Start()
Step()
Creature(2, true, pet)
mock.SetUnit("target", mock.units.nameplate2)
mock.fire("UNIT_TARGET", "nameplate2")
mock.RunTimers()
Died()
Stop()
local list = Pulls.List(j)
Eq(#list, 1, "the death is kept once even when combat ended first")
local death = list[1]
Eq(death.outcome, "died", "the player's actual death was recorded")
Eq(death.foes, 2, "duplicate unit tokens do not count the creature twice")
Eq(death.added, 1, "the second creature was visibly idle before it joined")
Eq(death.name, "Field Gnoll 2", "the additional creature gives the story its name")
Eq(death.actor, "pet", "the foe targeted the player's own pet")
Eq(death.opponent, "Field Gnoll 1", "the older enemy was still in the fight when the extra joined")
local entry = Entry(j, from)
local plan = ns.UI.JourneyText.PlanOuting(entry, j)
local story = plan.episodes[entry]
Eq(story and story.text, "I died in the fight.", "the outcome leads and the creature targeting stays in Details")
Check(table.concat(story.sources, " "):find("I was fighting a Field Gnoll 1 when a Field Gnoll 2 went for my pet.", 1, true),
    "Details keeps the original opponent and the extra creature's target")
local hidden = ns.UI.JourneyText.PlanOuting(entry, j, nil, { hidden = { [story.id] = true } })
local reading = ns.UI.JourneyText.OutingStory(entry, mock.now, nil, hidden)
Check(not table.concat(reading.lines, " "):find("I died", 1, true), "hiding the story removes the outcome from the reading page")

Section("the death event can arrive before the combat-end state settles")
for _, state in ipairs({ "still alive", "unreadable" }) do
    j = Fresh()
    for i = 1, 3 do Creature(i, true) end
    Start()
    mock.health = 8
    mock.fire("UNIT_HEALTH", "player")
    mock.secretDeath = state == "unreadable"
    Stop(true)
    mock.secretDeath, mock.dead = nil, true
    mock.fire("PLAYER_DEAD")
    mock.RunTimers()
    list = Pulls.List(j)
    Eq(#list, 1, "only one outcome was saved when the dead flag was " .. state)
    Eq(list[1].outcome, "died", "a death must override the earlier flag")
end

Section("visible owned totem and readable player health")
j = Fresh()
Creature(1, true)
owned.secretGUID = true
Creature(2, false, owned)
from = Start()
Step()
Creature(2, true, owned)
Step()
mock.health = 9
mock.fire("UNIT_HEALTH", "player")
mock.health = 73
Stop()
local close = Pulls.List(j)[1]
Check(close, "a low-health fight is kept even after recovery")
Eq(close.pct, 9, "uses a readable health sample")
Eq(close.actor, "totem", "readable ownership and matching live slot establish a totem even when its GUID is hidden")
owned.secretGUID = nil
Eq(close.outcome, "survived")
local parts = Pulls.Parts(close)
Eq(parts.outcome, "I made it through the fight.", "surviving leads in first person")
local details = table.concat(parts.sources, " ")
local plainDetails = ns.UI.YourDiary.PlainOutingText(details):gsub("\194\160", " ")
Check(plainDetails:find("went for my totem", 1, true)
    and plainDetails:find("I was at 9% health during the fight.", 1, true),
    "Details keeps the target and the low reading without assuming a fall: " .. plainDetails)
local measured = Journey.Append(j, "closeCalls", { t = close.t, seconds = close.t - close.started,
    pct = close.pct, name = "Field Gnoll 2" }, Journey.Spot())
Check(ns.Custom.Edit("close", measured, { description = "That was the last of my mana." }),
    "the measured close call can be annotated")
local measuredEntry = Entry(j, from)
local measuredStory = ns.UI.JourneyText.PlanOuting(measuredEntry, j).episodes[measuredEntry]
Eq(measuredStory.text, "That was the last of my mana.", "a note on a measured close call leads the matching fight")
Check(table.concat(measuredStory.sources, " "):find("9%%"), "the measured health survives in Details")

Section("a fight can begin with an already-low health reading")
j = Fresh()
mock.health = 7
for i = 1, 3 do Creature(i, true) end
from = Start()
Step()
Stop()
local alreadyLow = Pulls.List(j)[1]
Check(alreadyLow and alreadyLow.pct == 7 and alreadyLow.outcome == "survived", "the low sample is kept")
local lowDetails = table.concat(Pulls.Parts(alreadyLow).sources, " "):gsub("\194\160", " ")
Check(lowDetails:find("I was at 7% health during the fight.", 1, true),
    "a low reading at the start supports no claim that health fell: " .. lowDetails)

Section("same-name totem from another player")
j = Fresh()
Creature(1, true)
Creature(2, false, foreign)
Start()
Step()
Creature(2, true, foreign)
Step()
mock.health = 7
Stop()
Eq(#Pulls.List(j), 0, "a matching totem name alone cannot establish ownership or a second enemy")

Section("restrictions and a pack already fighting")
j = Fresh()
for i = 1, 3 do Creature(i, true) end
from = Start()
mock.health = mock.secret(4)
mock.fire("UNIT_HEALTH", "player")
Step()
Stop()
local pending = Pulls.List(j)[1]
Check(pending and pending.outcome == "observed" and not pending.pct, "unreadable health keeps context only")
Eq(pending.added, 0, "visibility at the start is not evidence of a late pull")
Eq(#Entry(j, from).badPulls, 0, "quiet pending evidence does not produce prose")
local calls = ns.CloseCalls.List(j)
Check(ns.Custom.Edit("close", calls[#calls], { description = "I needed a moment after that." }, true),
    "the player can mark the corresponding fight")
local confirmed = Entry(j, from).badPulls[1]
Check(confirmed and confirmed.confirmed and not confirmed.pct, "the user's close call becomes an outcome without a number")
local confirmedEntry = Entry(j, from)
local confirmedPlan = ns.UI.JourneyText.PlanOuting(confirmedEntry, j)
local confirmedStory = confirmedPlan.episodes[confirmedEntry]
Eq(confirmedStory and confirmedStory.text, "I needed a moment after that.", "the player's own note leads the selected story")
local confirmedReading = ns.UI.JourneyText.OutingStory(confirmedEntry, mock.now, nil, confirmedPlan)
Check(not table.concat(confirmedReading.details, " "):find("I needed a moment after that.", 1, true), "the marked fight is told only once")
for i = 1, 25 do
    local later = mock.now + i
    Pulls.Record(j, { t = later, started = later - 1, outcome = "observed", foes = 3 }, Journey.Spot())
end
Eq(#Pulls.List(j), 25, "quiet fights have a separate contribution limit")
Check(Entry(j, from).badPulls[1].confirmed, "new quiet fights do not evict the story the player kept")

Section("a newly visible mob and a normal two-enemy fight")
j = Fresh()
Creature(1, true)
Start()
Step()
Creature(2, true)
Step()
mock.health = 6
Stop()
Eq(#Pulls.List(j), 0, "a previously unread mob does not prove a late join")

Section("a late add requires another enemy still engaged")
j = Fresh()
Creature(1, true)
Creature(2, false, pet)
Start()
Step()
Creature(1, false)
Creature(2, true, pet)
Step()
mock.health = 6
Stop()
Eq(#Pulls.List(j), 0, "two sequential creatures were not a pack")

Section("a loading screen cancels the pending fight")
j = Fresh()
for i = 1, 3 do Creature(i, true) end
Start()
mock.fire("PLAYER_LEAVING_WORLD")
Died()
Eq(#Pulls.List(j), 0, "the encounter cannot follow a loading screen")

Section("matching creature names do not identify a killing blow with the add")
j = Fresh()
local where = Journey.Spot()
local pull = Pulls.Record(j, { t = mock.now, started = mock.now - 20,
    foes = 2, added = 1, name = "Skeletal Raider", outcome = "died" }, where)
local killingBlow = ns.Deaths.Died(mock.now, where)
ns.Deaths.Killer(killingBlow, { name = "Skeletal Raider", spell = "Strike", source = "recap" })
entry = Entry(j, mock.now - 20)
story = ns.UI.JourneyText.PlanOuting(entry, j).options[entry][1]
Eq(story.text, "I died in the fight.", "older entries stay readable without inventing the original opponent")
Eq(story.sources[1], "A Skeletal Raider killed me with Strike.", "Details retains the confirmed killer and spell")

pull.opponent = "Rotting Ghoul"
Eq(Pulls.Parts(pull, entry).opening, "I was fighting a Rotting Ghoul when a Skeletal Raider joined in.",
    "combat details name both opponents without attributing an unproven killing blow")
pull.opponent = "Skeletal Raider"
Eq(Pulls.Parts(pull, entry).opening, "I was fighting a Skeletal Raider when another joined in.",
    "distinct observed units can share a display name")
ns.Deaths.Killer(killingBlow, { name = "Rotting Ghoul", source = "recap" })
Eq(Pulls.Parts(pull, entry).sources[1], "A Rotting Ghoul killed me.",
    "a different confirmed killer is still credited in Details")

local function Flee(text, guid)
    mock.fire("CHAT_MSG_MONSTER_EMOTE", text, nil, nil, nil, nil, nil, nil, nil, nil, nil, 44, guid)
end

local function Aura(unit, spell)
    mock.fire("UNIT_AURA", unit, { addedAuras = { { spellId = spell } } })
end

Section("a flee attempt followed by two waves stays in Details without a consequence")
j = Fresh()
Creature(1, true)
Creature(2, false)
Creature(3, false)
Creature(4, false)
from = Start()
Step()
Flee("%s attempts to run away in fear!", mock.units.nameplate1.guid)
Creature(1, false)
Creature(2, true)
Step()
Step()
Creature(1, true)
Creature(3, true)
Creature(4, true)
Step()
Stop()
local escalation = Pulls.List(j)[1]
Eq(escalation.outcome, "observed", "the diary does not infer a narrow escape")
Eq(escalation.fear.kind, "fled", "the matched game emote identifies the flee attempt")
Eq(escalation.fear.name, "Field Gnoll 1", "the original creature stays attached to the cue")
Eq(escalation.fear.added, 3, "only confirmed late adds contribute, even when the first enemy stops targeting")
Eq(escalation.added, 3, "the opening opponent is not counted again on return")
Eq(escalation.foes, 4, "peak enemies is the number actually seen together")
Eq(escalation.waves, 2, "two creatures arriving in one sample form one wave")
local growing = Entry(j, from)
local growingPlan = ns.UI.JourneyText.PlanOuting(growing, j)
local growingStory = growingPlan.episodes[growing]
Eq(growingStory, nil, "waves alone do not become the story")
local grown = ns.UI.JourneyText.OutingStory(growing, mock.now, nil, growingPlan)
local growthDetails = table.concat(grown.details, " ")
Check(growthDetails:find("tried to flee", 1, true) and growthDetails:find("three more creatures joined", 1, true),
    "Details tells the order and the growth")
Check(not growthDetails:find("brought", 1, true), "the observations leave the cause of the late joins open")
for i = 1, 25 do
    local later = mock.now + i
    Pulls.Record(j, { t = later, started = later - 1, outcome = "observed", foes = 3 }, Journey.Spot())
end
Eq(Pulls.List(j)[1], escalation, "routine fights cannot evict a growing pull through the quiet limit")

Section("a fear aura must be readable, applied and on an engaged creature")
for _, case in ipairs({
    { unit = "nameplate1", spell = 5782, kind = "feared" },
    { unit = "nameplate1", spell = mock.secret(5782) },
    { unit = "nameplate2", spell = 5782 },
    { unit = "nameplate1", spell = 5246 },
    { unit = "nameplate1", spell = 5782, delayed = true },
    { text = mock.secret("%s attempts to run away in fear!"), participant = 1 },
    { text = "%s attempts to run away in fear!", participant = 2 },
    { text = "%s looks around for help.", participant = 1 },
}) do
    j = Fresh()
    Creature(1, true)
    Creature(2, false)
    from = Start()
    Step()
    if case.text then
        Flee(case.text, mock.units["nameplate" .. case.participant].guid)
    else
        Aura(case.unit, case.spell)
    end
    if case.delayed then for _ = 1, 9 do Step() end end
    Creature(2, true)
    Step()
    Stop()
    local rec = Pulls.List(j)[1]
    Eq(rec.added, 1, "readable combat growth remains available")
    Eq(rec.fear and rec.fear.kind, case.kind, "only a recent qualifying cue is connected to the growth")
    Eq(#Entry(j, from).badPulls, case.kind and 1 or 0, "the unconfirmed routine join stays out of the main account")
    if case.kind then
        Check(Pulls.Sentence(rec):find("fell under a fear spell", 1, true), "an applied aura gets its own wording")
    end
end

Section("repeated joins can be remembered without a fear cue")
j = Fresh()
Creature(1, true)
Creature(2, false)
Creature(3, false)
from = Start()
Creature(2, true)
Step()
Step()
Creature(3, true)
Step()
Stop()
local waves = Entry(j, from).badPulls[1]
Eq(waves.waves, 2, "successive late adds are counted in distinct waves")
Eq(waves.fear, nil, "timing never supplies fear by itself")
Eq(Pulls.Sentence(waves), "More creatures joined the fight in waves.", "growth is readable when fear evidence is unavailable")

Section("a flee cue does not bridge a defeated opponent to an otherwise separate fight")
j = Fresh()
Creature(1, true)
Creature(2, false)
Start()
Step()
Flee("Field Gnoll 1 attempts to run away in fear!", mock.units.nameplate1.guid)
mock.units.nameplate1.dead = true
Creature(2, true)
Step()
Stop()
Eq(#Pulls.List(j), 0, "the only earlier creature was already observed dead")

local function RunYards(seconds, yards)
    for _ = 1, seconds do
        mock.world.x = mock.world.x + yards
        Step()
    end
end

local function PursuitStart(pack)
    j = Fresh()
    mock.world = { x = 1000, y = 1000 }
    for i = 1, pack do Creature(i, true) end
    return Start()
end

local function OpenPursuit(journey, started, expanded)
    journey.sittings = ns.Sittings.Lines({ { from = started, to = mock.now + 1 } })
    ns.Campfire.Add(journey, started + 1, Journey.Spot())
    ns.UI.ShowJournal(nil, "journey")
    Check(ns.UI.YourDiary.OpenOutingAt(started), "the pursuit is visible in the normal outing page")
    local page = ns.UI.JourneyPage()
    if expanded and not page.outingDetails then
        for _, row in ipairs(page.items) do
            if row.chapterKey == "outing-details" then row.action(); break end
        end
        Check(page.outingDetails ~= nil, "the pursuit exposes Details")
    end
    local popup = StaticPopup_Show
    StaticPopup_Show = function(...)
        local dialog = popup(...)
        dialog.EditBox = CreateFrame("EditBox")
        return dialog
    end
    local copy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
    copy.action()
    StaticPopup_Show = popup
    local copied = mock.popups[#mock.popups].EditBox:GetText()
    ns.UI.YourDiary.ClearOutingCopy()
    return page, copied
end

Section("a long pursuit starts from a standstill and survives losing the nameplate")
from = PursuitStart(1)
for _ = 1, 35 do Step() end
RunYards(22, 6)
mock.SetUnit("nameplate1", nil)
Stop()
local pursuitEntry = Entry(j, from)
local chase = pursuitEntry.badPulls[1]
Check(chase and chase.pursuit, "the same directly engaged pursuer was observed throughout the run")
if chase and chase.pursuit then
    Eq(chase.pursuit.seconds, 22, "standing and fighting before the run does not lengthen the pursuit")
    Eq(chase.pursuit.name, "Field Gnoll 1")
    Eq(chase.outcome, "escaped")
    Check(chase.encounter, "the outcome belongs to the same combat episode")
end
local chasePlan = ns.UI.JourneyText.PlanOuting(pursuitEntry, j)
local chaseStory = chasePlan.episodes[pursuitEntry]
Check(chaseStory and chaseStory.text:find("Field Gnoll 1", 1, true) and chaseStory.text:find("got clear", 1, true),
    "the journal tells the pursuit and its outcome")

local where = Journey.Spot()
Journey.Append(j, "travels", { t = chase.t, encounter = chase.encounter, fought = true, retreated = true,
    leftCombat = true, arrival = { mapID = where.mapID, name = "Stonebrook Ford" }, subZone = "Stonebrook Ford" }, where)
local page, copied = OpenPursuit(j, from)
local sentence = "A Field Gnoll 1 was after me. I got clear."
local visible = false
for _, row in ipairs(page.items) do
    if row.text and ns.UI.YourDiary.PlainOutingText(row.text):find(sentence, 1, true) then visible = true end
end
Check(visible, "the full passage is printed on the outing page")
Check(copied:find(sentence, 1, true), "native Copy includes the same pursuit passage")
Check(not copied:find("22 seconds", 1, true), "the movement time stays out of the main reading")
local _, expanded = OpenPursuit(j, from, true)
Check(expanded:find(sentence, 1, true) and expanded:find("I was on the move for 22 seconds.", 1, true),
    "expanded Copy retains the recorded time alongside the pursuit passage")
Check(not copied:find("I backed away from the fight", 1, true), "the same retreat is not also told as a road story")

Section("a shorter retreat under heavy pressure is worth keeping")
from = PursuitStart(3)
RunYards(4, 7)
mock.health = 8
mock.fire("UNIT_HEALTH", "player")
RunYards(3, 7)
mock.health = 39
RunYards(4, 7)
Stop()
local rough = Entry(j, from).badPulls[1]
Check(rough and rough.pursuit and rough.outcome == "escaped", "several pursuers and low health justify a shorter account")
Eq(rough.pursuit.foes, 3, "the pack was observed during the run")
Eq(rough.pursuit.pct, 8, "the retreat retains readable health evidence")
Check(Pulls.Sentence(rough):find("recovered some health", 1, true), "the rise in health is reported while leaving the cause open")
local roughDetails = ns.UI.YourDiary.PlainOutingText(table.concat(Pulls.Parts(rough).sources, " ")):gsub("\194\160", " ")
Check(roughDetails:find("I was at 8% health during the pursuit.", 1, true),
    "Details reports the low reading during the pursuit: " .. roughDetails)

Section("a pursuit can begin with an already-low health reading")
from = PursuitStart(3)
mock.health = 8
mock.fire("UNIT_HEALTH", "player")
mock.health = 39
RunYards(12, 7)
Stop()
local lowAtStart = Entry(j, from).badPulls[1]
Check(lowAtStart and lowAtStart.pursuit and lowAtStart.pursuit.pct == 8,
    "the pursuit can include the low sample at the beginning of its first movement interval")
Check(lowAtStart and lowAtStart.pursuit and lowAtStart.pursuit.recovered
    and Pulls.Sentence(lowAtStart):find("I recovered some health.", 1, true),
    "the diary reports recovery without locating it within the movement interval")
local startingDetails = table.concat(Pulls.Parts(lowAtStart).sources, " "):gsub("\194\160", " ")
Check(startingDetails:find("I was at 8% health during the pursuit.", 1, true),
    "the low sample is reported without assuming the player was moving at that instant: " .. startingDetails)

Section("a minute-long pursuit keeps the sense of its length")
from = PursuitStart(1)
RunYards(68, 6)
Stop()
local long = Entry(j, from).badPulls[1]
Check(table.concat(Pulls.Parts(long).sources, " "):find("I was on the move for about a minute.", 1, true),
    "Details describes a little over a minute of movement without overstating it")

Section("a long pursuit can end in death")
from = PursuitStart(1)
RunYards(22, 6)
Died()
local fatalEntry = Entry(j, from)
local fatal = fatalEntry.badPulls[1]
Check(fatal and fatal.outcome == "died" and fatal.pursuit, "the final pursuit remains evidence for the death")
local fatalStory = ns.UI.JourneyText.PlanOuting(fatalEntry, j).episodes[fatalEntry]
Check(fatalStory and fatalStory.text:find("Field Gnoll 1", 1, true) and fatalStory.text:find("I died", 1, true)
    and not fatalStory.text:find("got clear", 1, true), "the pursuit and death are told as one passage")

Section("combat duration, normal repositioning, map jumps, and kills do not prove an escape")
for _, case in ipairs({ "standing", "brief", "jump", "circling", "defeated", "unreadable", "pet", "old low health" }) do
    from = PursuitStart(1)
    if case == "standing" then
        for _ = 1, 40 do Step() end
    elseif case == "brief" then
        RunYards(6, 7)
    elseif case == "jump" then
        RunYards(10, 6)
        RunYards(1, 160)
        RunYards(11, 6)
    elseif case == "circling" then
        for _ = 1, 4 do RunYards(5, 7); RunYards(5, -7) end
    elseif case == "unreadable" then
        mock.units.nameplate1.secretGUID = true
        RunYards(22, 6)
    elseif case == "pet" then
        mock.SetUnit("nameplate1target", pet)
        RunYards(22, 6)
    elseif case == "old low health" then
        mock.health = 8
        mock.fire("UNIT_HEALTH", "player")
        mock.health = 54
        for _ = 1, 8 do Step() end
        RunYards(11, 7)
    elseif case == "defeated" then
        RunYards(22, 6)
        Stop(true)
        mock.fire("PARTY_KILL", ns.ownGUID, mock.units.nameplate1.guid)
        mock.SetUnit("nameplate1", nil)
    end
    if mock.inCombat then Stop() else mock.RunTimers() end
    local rec = Pulls.List(j)[1]
    Check(not (rec and rec.pursuit), case .. " must leave no successful escape")
end

Section("a low reading before a pack formed is not evidence of a close call with the pack")
from = PursuitStart(1)
mock.health = 8
mock.fire("UNIT_HEALTH", "player")
mock.health = 79
Creature(2, true)
Creature(3, true)
Step()
Stop()
local laterPack = Pulls.List(j)[1]
Check(laterPack and laterPack.outcome == "observed" and not laterPack.pct,
    "the dangerous health reading is not attributed to the later pack")

Section("an observed stun can interrupt a pursuit and an ally can hinder the pursuer")
from = PursuitStart(1)
mock.SetUnit("party1", T.F.FRIEND)
_G.UnitCanAssist = function(_, token) return token == "party1" end
_G.UnitInParty = function(token) return token == "party1" end
_G.C_Spell = {
    IsSpellCrowdControl = function(id) return id == 122 end,
}
local control
_G.C_LossOfControl = {
    GetActiveLossOfControlDataCount = function() return control and 1 or 0 end,
    GetActiveLossOfControlData = function(index) if index == 1 then return control end end,
    GetActiveLossOfControlDataByUnit = function(unit, index) if unit == "party1" and index == 1 then return control end end,
}
local function Applied(unit, id, name, source, instance)
    mock.fire("UNIT_AURA", unit, { addedAuras = {
        { spellId = id, name = name, sourceUnit = source, auraInstanceID = instance, isHarmful = true },
    } })
end
RunYards(12, 6)
Applied("player", 17140, "Boulder Stun", "nameplate1", 1)
control = { locType = "STUN", spellID = 17140, auraInstanceID = 1, displayText = "Stunned" }
mock.fire("LOSS_OF_CONTROL_ADDED", "player", 1)
RunYards(4, 0)
control = nil
Applied("player", 2974, "Wing Clip", "nameplate1", 2)
Applied("nameplate1", 122, "Frost Nova", "party1", 1)
Applied("player", 999999, mock.secret("Hidden effect"), mock.secret("party1"), 3)
Creature(2, false)
Applied("nameplate2", 122, "Frost Nova", "party1", 1)
RunYards(7, 2)
RunYards(10, 6)
Stop()
local conditionsEntry = Entry(j, from)
local interrupted = conditionsEntry.badPulls[1]
Check(interrupted and interrupted.pursuit, "confirmed loss of movement can bridge an otherwise broken pursuit")
Eq(interrupted.pursuit.seconds, 29, "slowed steps count and time held still does not inflate movement time")
local conditions = interrupted.pursuit.conditions
Eq(#conditions, 3, "the stun is deduplicated and unrelated and unreadable effects are excluded")
Eq(conditions[1].source, "foe", "the creature was the observed caster of the stun")
Eq(conditions[1].control, "STUN", "the control type comes from the client")
Eq(conditions[2].spell, "Wing Clip", "a readable slow aura can be kept without a control event")
Eq(conditions[3].source, "ally", "the party member was the observed caster on the pursuer")
local conditionStory = ns.UI.JourneyText.PlanOuting(conditionsEntry, j).episodes[conditionsEntry]
Check(conditionStory and conditionStory.text:find("Boulder Stun", 1, true)
    and conditionStory.text:find("An ally used Frost Nova", 1, true)
    and conditionStory.text:find("was after me.", 1, true)
    and conditionStory.text:find("I got clear.", 1, true), "the journal credits both sides before the outcome")
Check(table.concat(conditionStory.sources, " "):find("Wing Clip", 1, true), "Details keeps the readable slow")
Check(table.concat(conditionStory.sources, " "):find("I was on the move for 29 seconds.", 1, true),
    "Details keeps the measured movement time without crowding the chase")
local _, conditionCopy = OpenPursuit(j, from)
Check(conditionCopy:find("A foe used Boulder Stun on me.", 1, true)
    and conditionCopy:find("An ally used Frost Nova", 1, true), "Copy preserves the same effects and casters")

Section("effects use only attribution and timing established in the evidence")
from = PursuitStart(1)
mock.SetUnit("party1", T.F.FRIEND)
Applied("player", 2974, "Earlier Slow", "nameplate1", 3)
for _ = 1, 10 do Step() end
RunYards(7, 6)
control = { locType = "ROOT", spellID = mock.secret(55), auraInstanceID = 2 }
mock.fire("LOSS_OF_CONTROL_ADDED", "player", 1)
control = nil
Applied("player", 55, "Vines", mock.secret("party1"), 2)
Applied("party1", 56, "Daze", "nameplate1", 2)
mock.fire("UNIT_AURA", "player", { addedAuras = {
    { spellId = 1044, name = "Blessing of Freedom", sourceUnit = "party1", duration = 10, isHelpful = true },
} })
control = { locType = "SILENCE", spellID = mock.secret(15487), displayText = "Silenced" }
mock.fire("LOSS_OF_CONTROL_ADDED", "party1", 1)
control = nil
RunYards(15, 6)
Stop()
local exact = Entry(j, from).badPulls[1]
local exactFacts = exact.pursuit.conditions
Eq(#exactFacts, 4, "only effects applied during the recorded run are kept")
Eq(exactFacts[1].spell, "Vines", "a later aura event can identify the exact control instance")
Eq(exactFacts[1].source, nil, "a secret caster stays unknown")
Eq(exactFacts[2].target, "ally", "a party recipient is distinct from the recorder and the pursuer")
Eq(exactFacts[2].source, "foe", "a confirmed enemy effect on an ally is kept")
Eq(exactFacts[3].source, "ally", "a brief helpful effect is credited to its observed ally")
Check(Pulls.Sentence(exact):find("I was affected by Vines.", 1, true), "the journal does not invent an actor for the root")
Check(table.concat(Pulls.Parts(exact).sources, " "):find("An ally was under a disabling effect (Silenced).", 1, true),
    "a readable condition remains a state even when the spell is unreadable")

Section("standing still without a movement restriction still breaks a pursuit")
from = PursuitStart(1)
RunYards(12, 6)
control = { locType = "SILENCE", spellID = 15487, displayText = "Silenced" }
mock.fire("LOSS_OF_CONTROL_ADDED", "player", 1)
RunYards(5, 0)
control = nil
RunYards(12, 6)
Stop()
Eq(#Entry(j, from).badPulls, 0, "a silence does not explain a movement gap")
