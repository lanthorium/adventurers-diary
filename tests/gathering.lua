local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local ns = T.Boot()
local G, J = ns.Gathering, ns.Journey

local VEIN, HERB = "GameObject-0-10-0-22-1731-01", "GameObject-0-10-0-22-1620-01"
local RAPTOR, OTHER = "Creature-0-10-0-22-1234-01", "Creature-0-10-0-22-1234-02"
local ORE = "|Hitem:2770|h[Copper Ore]|h"
local FLOWER = "|Hitem:2450|h[Briarthorn]|h"
local THISTLE = "|Hitem:2452|h[Swiftthistle]|h"
local SKIN = "|Hitem:2319|h[Medium Leather]|h"
local MINE, HERBALISM, SKINNING = 2576, 2366, 8613

mock.SetUnit("player", F.Like(F.SELF, { level = 18 }))
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Red Rocks"
mock.position, mock.world = { x = 0.4, y = 0.6 }, { x = 400, y = 600, inst = 1 }
C_Map.GetMapLevels = function() return 24, 31 end
LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %s.", "You receive loot: %sx%d."
mock.fire("PLAYER_ENTERING_WORLD")
local j = J.Mine()
local function Move(x)
    mock.position.x, mock.world.x = 0.4 + (x - 400) / 5000, x
    ns.Fire("SD_ROAD_SAMPLE", j, { t = mock.now, mapID = mock.mapID, subZone = mock.subZone,
        x = mock.position.x, y = mock.position.y,
        wx = x, wy = mock.world.y, inst = mock.world.inst })
end
local function Cast(name, guid, spell)
    mock.fire("UNIT_SPELLCAST_SENT", "player", name, guid, spell)
end
local function Complete(guid, spell)
    mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spell)
end
local function Offer(items, event)
    mock.loot = items
    mock.fire(event or "LOOT_READY")
end
local function Receive(item, amount, id, guid)
    local fmt = amount and LOOT_ITEM_SELF_MULTIPLE or LOOT_ITEM_SELF
    mock.fire("CHAT_MSG_LOOT", fmt:format(item, amount), "", nil, nil, nil, nil, nil, nil, nil, nil, id, guid)
end
local function Last()
    local list = G.List(j)
    return list[#list]
end

Section("an actual departure and the same vein on the way back")
mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = VEIN })
Cast("Copper Vein", "mine-one", MINE)
mock.fire("PLAYER_REGEN_DISABLED")
local started = mock.now
mock.fire("UNIT_SPELLCAST_INTERRUPTED", "player", "mine-one", MINE)
mock.fire("UNIT_SPELLCAST_FAILED", "player", "mine-one", MINE)
local first = Last()
Eq(first.attempts, 1, "failed and interrupted events counted one attempt twice")
Eq(first.outcome, "interrupted", "a confirmed interruption was lost")
Eq(first.early, 24, "below-range visit lost the observed map range")
Eq(first.level, 18, "capture used the current level instead of the attempt level")
mock.now = mock.now + 8
Move(480)
mock.fire("PLAYER_REGEN_ENABLED")
Check(G.Encounter(first).started == started and G.Encounter(first).t == mock.now
    and G.Encounter(first).mapID == mock.mapID and not G.Encounter(first).attacker,
    "the exact fight window was lost or became attacker evidence")
Check(not G.Encounter(first).escape and not G.Encounter(first).retreat, "a location jump invented a chase")

mock.now = mock.now + 15
Move(400)
Cast("Copper Vein", "mine-two", MINE)
-- READY can be sent before success when it already names the exact source.
Offer({ { link = ORE, sources = { VEIN, 2 } } })
Receive(ORE, 2, 101)
Complete("mine-two", MINE)
Complete("mine-two", MINE)
mock.fire("LOOT_OPENED")
local back = Last()
Eq(back.site, first.site, "same site lost its earlier visit")
Eq(back.visit, 2, "documented return did not make a separate visit")
Check(back.exactReturn, "matching the same observed spawn did not identify a return")
Check(back.recovery and back.recovery.t == G.Encounter(first).t and back.recovery.returned,
    "the same-vein harvest lost its earlier fight")
Check(G.Summary(back):find("same vein after the fight", 1, true) and G.Summary(back):find("Copper Ore", 1, true),
    "the return and confirmed ore do not read together")
Eq(back.taps, 1, "duplicate success counted as a second tap")
Eq(back.yield[1].count, 2, "fast loot or a just-before-success receipt was lost")
Check(back.yield[1].first, "first material was not pinned to its own receipt")
mock.now = mock.now + 5
Cast("Copper Vein", "mine-three", MINE)
Complete("mine-three", MINE)
Offer({ { link = ORE, sources = { VEIN, 1 } } })
mock.fire("LOOT_OPENED")
Receive(ORE, 1, 102)
Receive(ORE, 1, 102)
Eq(Last(), back, "repeated swings made a new visit")
Eq(back.attempts, 1, "several taps on the same attempt became retries")
Eq(back.yield[1].count, 3, "duplicated loot snapshot or receipt changed the counted yield")
Eq(#G.History(j, back), 2, "the map history did not join both visits")

Section("returns survive gathering elsewhere, including multiple returns to one spawn")
local otherVein = "GameObject-0-10-0-22-1731-02"
for i = 1, 2 do
    mock.now = mock.now + 10
    Move(490)
    mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = otherVein })
    Cast("Copper Vein", "other-vein-" .. i, MINE)
    Complete("other-vein-" .. i, MINE)
    mock.now = mock.now + 10
    Move(400)
    mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = VEIN })
    Cast("Copper Vein", "original-vein-" .. i, MINE)
    Complete("original-vein-" .. i, MINE)
    local revisit = Last()
    Eq(revisit.site, back.site, "gathering at another node lost the original site")
    Check(revisit.exactReturn and revisit.exactReturns == i + 1, "the same spawn lost a confirmed return")
end

Section("an observed herb, actual receipts and a verified escape")
mock.now = mock.now + 31
Move(650)
mock.SetUnit("softinteract", { name = { "Briarthorn" }, guid = HERB })
local OGRE = "Creature-0-10-0-22-9900-01"
local realHostiles = ns.ObservedHostiles
local realIsUnit, realThreat = UnitIsUnit, UnitThreatSituation
ns.ObservedHostiles = function(radius)
    return radius >= 24 and { { guid = OGRE, unit = "nameplate1", name = "Ridge Ogre", level = 28 } } or {}
end
UnitIsUnit = function(unit, other) return unit == "nameplate1target" and other == "player" end
UnitThreatSituation = function(player, unit) return player == "player" and unit == "nameplate1" and 3 or nil end
Cast("Briarthorn", "herb-one", HERBALISM)
Complete("herb-one", HERBALISM)
Offer({ { link = FLOWER, sources = { HERB, 1 } }, { link = THISTLE, sources = { HERB, 1 } } }, "LOOT_OPENED")
Receive(FLOWER, nil, 103)
Receive(THISTLE, nil, 104)
local herb = Last()
Check(herb.secondary and #herb.yield == 2, "confirmed first secondary yield was lost")
Eq(herb.highestFoe, 28, "observed higher-level creature was lost")
mock.fire("PLAYER_REGEN_DISABLED")
for x = 670, 710, 20 do
    mock.now = mock.now + 1
    Move(x)
    mock.RunTimers()
end
mock.fire("PLAYER_REGEN_ENABLED")
local herbFight = G.Encounter(herb)
Check(herbFight.combatAfter and herbFight.attacker == "Ridge Ogre" and herbFight.escape,
    "the separate timing, attacker, and escape facts were lost")
ns.ObservedHostiles = realHostiles
UnitIsUnit, UnitThreatSituation = realIsUnit, realThreat

Section("the capture keeps combat timing when a fight starts before the pick")
mock.now = mock.now + 20
Move(750)
mock.fire("PLAYER_REGEN_DISABLED")
local existingFight = mock.now
Cast("Briarthorn", "herb-under-fire", HERBALISM)
Complete("herb-under-fire", HERBALISM)
mock.now = mock.now + 2
mock.fire("PLAYER_REGEN_ENABLED")
local existing = G.Encounter(Last())
Check(existing.duringCombat and existing.started == existingFight and existing.t == mock.now,
    "a fight already underway lost its exact window")
local actual = ns.CombatStories.List(j)
Eq(Last().harvestFight, actual[#actual].diaryRecordID, "the successful cast carries the exact active fight reference")
Check(G.Summary(Last()):find("You started gathering during combat.", 1, true),
    "the history lost combat timing")

Section("only the exact skinned animal can be attributed to its recorded killer")
local friend = F.FRIEND.guid
ns.Characters.Observe(friend, { first = "Mara" })
ns.Roster.Update({ [friend] = { near = true } }, true)
mock.now = mock.now + 70
Move(880)
mock.SetUnit("softinteract", nil)
mock.fire("PARTY_KILL", friend, RAPTOR)
local beforeLoot = #G.List(j)
Offer({ { link = SKIN, sources = { RAPTOR, 1 } } })
Receive(SKIN, nil, 105)
Eq(#G.List(j), beforeLoot, "ordinary corpse loot invented a skinning")
Cast("Raptor", "skin-one", SKINNING)
Complete("skin-one", SKINNING)
Offer({ { link = SKIN, sources = { RAPTOR, 1, OTHER, 1 } } })
Receive(SKIN, 2, 106)
local ambiguous = Last()
Eq(#ambiguous.yield, 0, "coalesced same-species corpses supplied an invented yield")
Eq(ambiguous.killBy, nil, "a second same-species corpse borrowed Mara's kill")
mock.now = mock.now + 20
mock.SetUnit("softinteract", { name = { "Raptor" }, guid = RAPTOR })
local isDead = UnitIsDeadOrGhost
UnitIsDeadOrGhost = function(unit) return unit == "softinteract" or isDead(unit) end
Cast("Raptor", "skin-two", SKINNING)
Complete("skin-two", SKINNING)
Offer({ { link = SKIN, sources = { RAPTOR, 1 } } }, "LOOT_OPENED")
Receive(SKIN, nil, 107)
local skin = Last()
Eq(skin.killBy, friend, "confirmed same carcass lost its teammate")
Eq(skin.yield[1].count, 1, "confirmed hide missing")
mock.SetUnit("softinteract", { name = { "Raptor" }, guid = OTHER })
Cast("Raptor", "skin-next-carcass", SKINNING)
Complete("skin-next-carcass", SKINNING)
Offer({ { link = SKIN, sources = { OTHER, 2 } } }, "LOOT_OPENED")
Receive(SKIN, 2, 109)
local secondSkin = Last()
Check(secondSkin ~= skin and secondSkin.site == skin.site and secondSkin.visit == skin.visit,
    "separate carcasses shared one record or invented a second visit")
Check(secondSkin.killBy == nil and secondSkin.yield[1].count == 2 and skin.yield[1].count == 1,
    "one carcass borrowed the other carcass's killer or material")
mock.fire("LOOT_CLOSED")
mock.now = mock.now + 10
local mixedCorpse = "Creature-0-10-0-22-1234-03"
mock.fire("PARTY_KILL", friend, mixedCorpse)
mock.SetUnit("softinteract", { name = { "Raptor" }, guid = mixedCorpse })
Cast("Raptor", "skin-mixed-open", SKINNING)
Complete("skin-mixed-open", SKINNING)
Offer({ { link = SKIN, sources = { mixedCorpse, 1 } } })
Receive(SKIN, 1, 113)
Offer({ { link = SKIN, sources = { mixedCorpse, 1, OTHER, 1 } } }, "LOOT_OPENED")
Receive(SKIN, 2, 112)
Eq(Last().killBy, nil, "a mixed loot window cannot credit the killer from a provisional offer")
Eq(#Last().yield, 0, "the same mixed window cannot attach an ambiguous hide")
mock.fire("LOOT_CLOSED")
ns.Characters.Forget(friend)
Eq(skin.killBy, nil, "forgotten teammate kept their name aboard the gathering record")
UnitIsDeadOrGhost = isDead
mock.SetUnit("softinteract", nil)

Section("missing receipts, no invented successes and an opt-out")
mock.now = mock.now + 35
Move(1000)
Cast("Copper Vein", "unknown-identity", MINE)
Complete("unknown-identity", MINE)
Offer({ { link = ORE, sources = { "GameObject-0-10-0-22-9999-01", 1 } } })
Receive(ORE, nil, 110)
Check(Last().outcome == "gathered" and #Last().yield == 0, "an unrelated object loaned its loot to an unverified cast")
local tooltip = C_TooltipInfo
C_TooltipInfo = { GetWorldCursor = function() return { guid = VEIN, lines = { { leftText = "Copper Vein" } } } end }
Move(1060)
Cast("Copper Vein", "cursor-vein", MINE)
Complete("cursor-vein", MINE)
Offer({ { link = ORE, sources = { VEIN, 1 } } }, "LOOT_OPENED")
Receive(ORE, nil, 111)
Check(Last().yield[1] and Last().yield[1].count == 1, "an exact world-cursor object could not prove a source")
C_TooltipInfo = tooltip
mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = VEIN })
Move(1100)
Cast("Copper Vein", "full-bags", MINE)
Complete("full-bags", MINE)
Offer({ { link = ORE, sources = { VEIN, 1 } } })
mock.fire("LOOT_CLOSED")
mock.now = mock.now + 3
Receive(ORE, nil, 108)
local full = Last()
Eq(full.outcome, "gathered", "verified action was dropped without a receipt")
Eq(#full.yield, 0, "offered or unrelated later loot became a receipt")
Move(1300)
Cast("Copper Vein", "low-skill", MINE)
mock.fire("UNIT_SPELLCAST_FAILED", "player", "low-skill", MINE)
Eq(Last().outcome, "attempted", "a generic failure invented a specific interruption")
Move(1600)
Cast("Mithril Deposit", "death-before-the-result", MINE)
mock.fire("PLAYER_REGEN_DISABLED")
local toldDeath
ns.On("SD_YOU_DIED", function(_, death) toldDeath = death end)
mock.dead = true
mock.fire("PLAYER_REGEN_ENABLED")
mock.fire("PLAYER_DEAD")
Check(G.Encounter(Last()).death and Last().outcome == "attempted" and #Last().yield == 0, "death invented a successful result")
ns.Fire("SD_DEATH_RECAP", toldDeath, { npcID = 9900, name = "Ridge Ogre" })
Eq(G.Encounter(Last()).killer, "Ridge Ogre", "the death recap could not update the joined attempt")
mock.dead = false
ns.SetSetting("keepRoute", false)
local count = #G.List(j)
Cast("Copper Vein", "disabled", MINE)
Complete("disabled", MINE)
Eq(#G.List(j), count, "disabled route kept a gather")

Section("a material name finds the retained outing")
local recap, ctx = ns.JourneyRecap.For(ns.ownGUID)
local index = ns.JourneyDays.Build(j, ctx, recap)
local found = ns.JournalMemories.Find(index, ns.ownGUID, "swiftthistle")
Eq(#found, 1, "the dated diary could not find an observed yield")
Eq(found[1].clue, "Swiftthistle", "search does not explain the material match")

Section("repeat bonus materials and blue drops from confirmed loot")
ns.SetSetting("keepRoute", true)
C_Map.GetMapLevels = nil
local ARCANE = "|Hitem:12363|h[Arcane Crystal]|h"
local STONE = "|Hitem:2835|h[Rough Stone]|h"
local PYRITE = "|Hitem:249391|h[Pyrite]|h"
local BLUE = "|Hitem:90099|h[Crystalline Curio]|h"
local THORIUM = "GameObject-0-10-0-22-175404-01"
local lootSlotInfo = GetLootSlotInfo
GetLootSlotInfo = function(slot)
    local row = mock.loot[slot]
    return nil, nil, nil, nil, row and row.quality
end
local receiptLine = 5000
local function LootFrom(x, name, spawn, skill, castID, offers, receipts)
    mock.now = mock.now + 25
    Move(x)
    mock.SetUnit("softinteract", { name = { name }, guid = spawn })
    Cast(name, castID, skill)
    Complete(castID, skill)
    Offer(offers)
    for _, receipt in ipairs(receipts) do
        receiptLine = receiptLine + 1
        Receive(receipt[1], receipt[2], receiptLine)
    end
    mock.fire("LOOT_CLOSED")
    return Last()
end
local function Material(rec, id)
    for _, item in ipairs(rec.yield) do if item.itemID == id then return item end end
end

for attempt = 1, 2 do
    local before = #G.List(j)
    local rec = LootFrom(1700 + 100 * attempt, "Rich Thorium Vein", THORIUM, MINE, "thorium-" .. attempt, {
        { link = ARCANE, sources = { THORIUM, 2 }, quality = 2 },
        { link = BLUE, sources = { THORIUM, 1 }, quality = 3 },
    }, { { ARCANE, 2 }, { BLUE } })
    local crystal, blue = Material(rec, 12363), Material(rec, 90099)
    Check(crystal and crystal.count == 2 and G.NotableYield(rec, crystal), "the gem did not highlight without blue quality")
    Check(blue and blue.quality == 3 and G.NotableYield(rec, blue), "the slot's observed rare quality was lost")
    Check(G.Highlight(rec), "the confirmed drop did not earn a gathering mark")
    Eq(#G.List(j), before + 1, "gathering's loot was also recorded as an ordinary drop")
    if attempt == 2 then Check(not crystal.first and not blue.first, "the second find was recorded as a first") end
end

local secondHerb = LootFrom(2100, "Briarthorn", HERB, HERBALISM, "thistle-again", {
    { link = THISTLE, sources = { HERB, 1 }, quality = 1 },
}, { { THISTLE } })
local thistle = Material(secondHerb, 2452)
Check(thistle and not thistle.first and G.HasNotableYield(secondHerb), "a repeat bonus herb went unmarked")
local plain = LootFrom(2250, "Copper Vein", VEIN, MINE, "plain-ore-with-stone", {
    { link = ORE, sources = { VEIN, 1 }, quality = 1 },
    { link = STONE, sources = { VEIN, 1 }, quality = 1 },
    { link = PYRITE, sources = { VEIN, 1 }, quality = 2 },
    { link = BLUE, sources = { VEIN, 1 }, quality = 3 },
    { link = BLUE, sources = { RAPTOR, 1 }, quality = 3 },
    { link = ARCANE, sources = { VEIN, 1 }, quality = 2 },
    { link = ARCANE, sources = {}, quality = 2 },
}, { { ORE }, { STONE }, { BLUE }, { ARCANE } })
Check(not G.HasNotableYield(plain) and #plain.yield == 2,
    "ordinary stone, an unlooted offer, or ambiguous blue loot became a noteworthy mining find")
local pyrite = LootFrom(2350, "Copper Vein", VEIN, MINE, "confirmed-pyrite", {
    { link = PYRITE, sources = { VEIN, 1 }, quality = 2 },
}, { { PYRITE } })
Check(G.HasNotableYield(pyrite), "a confirmed Forever Scarce material went unmarked")

Section("repeat rare creature and chest loot with confirmed receipts")
local function OpenWorld(x, guid, name, item, quality, quantity, event, fromItem)
    mock.now = mock.now + 20
    Move(x)
    mock.SetUnit("softinteract", { name = { name }, guid = guid })
    mock.loot = { { link = item, quality = quality, sources = { guid, quantity } } }
    mock.fire(event or "LOOT_READY", true, fromItem)
end
local CHEST = "GameObject-0-10-0-22-2843-03"
for attempt = 1, 2 do
    local before = #G.List(j)
    OpenWorld(2400 + 60 * attempt, RAPTOR, "Raptor", BLUE, 3, 2)
    mock.fire("LOOT_OPENED", true, false)
    Receive(BLUE, nil, 220 + attempt, F.FRIEND.guid)
    mock.fire("LOOT_CLOSED")
    Check(#G.List(j) == before, "an offered item or someone else's receipt became a rare find")
    Receive(BLUE, 1, 220 + attempt)
    Receive(BLUE, 1, 220 + attempt)
    local world = Last()
    Check(#G.List(j) == before + 1 and world.skill == "loot" and world.subject == "Raptor"
        and world.yield[1].count == 1, "the repeated or duplicate creature receipt was mishandled")
end
OpenWorld(2600, CHEST, "Battered Chest", BLUE, nil, 1, "LOOT_OPENED")
Receive("|cff0070dd" .. BLUE .. "|r", 1, 230)
Check(Last().skill == "loot" and Last().subject == "Battered Chest" and Last().yield[1].quality == 3,
    "the chest's rare-quality chat link was not matched to the offer")
mock.fire("LOOT_CLOSED")
local endCount = #G.List(j)
OpenWorld(2650, CHEST, "Battered Chest", STONE, 1, 1)
Receive(STONE, nil, 231)
mock.fire("LOOT_CLOSED")
OpenWorld(2700, "Item-1-0-41", "Bag", BLUE, 3, 1, "LOOT_OPENED", true)
Receive(BLUE, nil, 232)
mock.fire("LOOT_CLOSED")
OpenWorld(2750, "GameObject-0-10-0-22-35591-01", "Bobber", BLUE, 3, 1)
Receive(BLUE, nil, 233)
mock.fire("LOOT_CLOSED")
mock.now = mock.now + 20
Offer({ { link = BLUE, quality = 3, sources = { CHEST, 1 } }, { link = BLUE, quality = 3, sources = {} } })
Receive(BLUE, 2, 234)
mock.fire("LOOT_CLOSED")
Eq(#G.List(j), endCount, "ordinary materials, bags, fishing, or unresolved slots created an outdoor rare find")
IsFishingLoot = function() return true end
OpenWorld(2800, "GameObject-0-10-0-22-180901-01", "Fishing Pool", BLUE, 3, 1)
mock.fire("LOOT_OPENED", true, false)
Receive(BLUE, nil, 235)
mock.fire("LOOT_CLOSED")
IsFishingLoot = nil
Eq(#G.List(j), endCount, "a verified fishing pool's rare loot is not an outdoor-loot record")
GetLootSlotInfo = lootSlotInfo

Section("a full ordinary harvest leaves room for a notable receipt")
local crowded = { skill = "mining", yield = {} }
for i = 1, 12 do G.Yield(j, crowded, 98000 + i, "Routine ore", nil, 1, 1) end
G.Yield(j, crowded, 98013, "Ordinary stone", nil, 1, 1)
G.Yield(j, crowded, 98014, "Blue Crystal", nil, 1, 3)
Check(#crowded.yield == 13 and crowded.yield[13].first and G.HasNotableYield(crowded)
    and not j.gatheringMaterials["mining:98013"], "a full stop lost the significant drop or recorded an omitted material as found")

Section("the observed fights near two gatherings stay distinct")
mock.now = mock.now + 90
Move(2900)
mock.fire("PLAYER_REGEN_DISABLED")
local recoveryStarted = mock.now
mock.now = mock.now + 3
mock.fire("PLAYER_REGEN_ENABLED")
local recoveryAt = mock.now
mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = VEIN })
mock.now = mock.now + 1
Cast("Copper Vein", "after-fight-no-prior-attempt", MINE)
Complete("after-fight-no-prior-attempt", MINE)
local recovered = Last()
mock.now = mock.now + 2
Move(3000)
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 2
mock.fire("PLAYER_REGEN_ENABLED")
Check(recovered.recovery and recovered.recovery.t == recoveryAt and recovered.recovery.started == recoveryStarted
    and recovered.recovery.mapID == mock.mapID, "the earlier fight's exact context was lost or borrowed from another fight")
Check(not G.Encounter(recovered).attacker and not G.Summary(recovered):find("a close call", 1, true),
    "a fight ending nearby was given an unobserved outcome")
local recorded = ns.CloseCalls.List(j)
local original
for _, fight in ipairs(recorded) do
    if fight.t == recoveryAt then original = fight; break end
end
Check(ns.Custom.Edit("close", original, { description = "I waited for the path to clear." }, true),
    "the prior fight did not allow a Close Call")
local combined = ns.JourneyRecap.Gather(j, recovered.t, recovered.t + 1, {})
Check(combined.gatheringStory == recovered and combined.gatheringCloseCall
    and combined.gatheringCloseCall.customOf == original,
    "marking the fight did not join the immediate harvest across chapter boundaries")
local account = G.Summary(recovered, combined.gatheringLink)
local remembered = account:find("I waited for the path to clear.", 1, true)
local mined = account:find("You mined Copper Vein.", 1, true)
Check(remembered and mined and remembered < mined, "the confirmed fight did not read before the immediate harvest")
Cast("Copper Vein", "other-place", MINE)
Complete("other-place", MINE)
Check(not (Last().recovery and Last().recovery.t == recoveryAt), "a nearby timestamp alone joined an unrelated fight")

Section("an attempt with no client result can join a marked fight")
mock.now = mock.now + 30
Move(3100)
C_Map.GetMapLevels = nil
Cast("Copper Vein", "unreported-attempt", MINE)
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 3
mock.fire("PLAYER_REGEN_ENABLED")
local finishedFight = recorded[#recorded]
mock.now = mock.now + 11
mock.RunTimers()
local attempted = Last()
Check(attempted.outcome == "attempted" and attempted.encounter.t == finishedFight.t,
    "the attempt was lost while waiting for a cast result")
local contextOnly = ns.JourneyRecap.Gather(j, attempted.t, finishedFight.t + 1, {})
Eq(contextOnly.gatheringStory, nil, "the unfinished attempt and routine fight became a highlight")
Check(ns.Custom.Edit("close", finishedFight, {}, true), "the recorded fight could not be marked")
local withAttempt = ns.JourneyRecap.Gather(j, attempted.t, finishedFight.t + 1, {})
Check(withAttempt.gatheringStory == attempted and withAttempt.gatheringCloseCall,
    "the marked fight did not bring the attempted gather into the story")
C_Map.GetMapLevels = function() return 24, 31 end

Section("a retreat keeps an unfinished attempt without inventing an attacker or an escape")
mock.now = mock.now + 90
Move(3200)
ns.ObservedHostiles = function()
    return { { guid = OGRE, unit = "nameplate1", name = "Ridge Ogre", level = 28 } }
end
UnitIsUnit = function(unit, other) return unit == "nameplate1target" and other == "player" end
UnitThreatSituation = function() return 0 end
Cast("Copper Vein", "leave-without-result", MINE)
mock.fire("PLAYER_REGEN_DISABLED")
for x = 3220, 3260, 20 do
    mock.now = mock.now + 1
    Move(x)
    mock.RunTimers()
end
mock.fire("PLAYER_REGEN_ENABLED")
local abandoned = Last()
local retreat = G.Encounter(abandoned)
Check(abandoned.outcome == "abandoned" and abandoned.leftBehind and retreat.retreat,
    "an attempt without a spell result was lost when the player retreated")
Check(not retreat.attacker and not retreat.escape and not G.Summary(abandoned):find("Ridge Ogre", 1, true),
    "a watching hostile or a retreat was narrated as a named chase")
mock.now = mock.now + 20
Move(3200)
Cast("Copper Vein", "recover-abandoned-attempt", MINE)
Complete("recover-abandoned-attempt", MINE)
local later = Last()
Check(later.site == abandoned.site and later.recovery and later.recovery.retreat and later.recovery.returned,
    "the later harvest lost the unsuccessful retreat on the same vein")
ns.ObservedHostiles = realHostiles
UnitIsUnit, UnitThreatSituation = realIsUnit, realThreat

Section("changed world identity and feign death cannot connect a later gather to danger")
mock.now = mock.now + 90
Move(3400)
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 2
mock.fire("PLAYER_REGEN_ENABLED")
mock.world.inst = 2
Cast("Copper Vein", "different-world", MINE)
Complete("different-world", MINE)
local elsewhere = Last()
Eq(elsewhere.recovery, nil, "a different world at the same map coordinates borrowed a close call")
local wasFeigning = UnitIsFeignDeath
UnitIsFeignDeath = function(unit) return unit == "player" end
mock.fire("PLAYER_DEAD")
UnitIsFeignDeath = wasFeigning
Check(not G.Encounter(elsewhere).death, "Feign Death became a death next to the gathered vein")

Section("pausing the route drops an unfinished attempt")
mock.now = mock.now + 90
Move(3550)
local pausedCount = #G.List(j)
Cast("Copper Vein", "not-kept", MINE)
mock.fire("PLAYER_REGEN_DISABLED")
mock.now = mock.now + 2
mock.fire("PLAYER_REGEN_ENABLED")
ns.SetSetting("keepRoute", false)
ns.SetSetting("keepRoute", true)
mock.now = mock.now + 13
mock.RunTimers()
Eq(#G.List(j), pausedCount, "a deferred attempt returned after capture was turned off")

Section("a routine attempt cannot hide a later notable haul")
local at = mock.now + 60
local plain = { t = at, skill = "mining", outcome = "abandoned", leftBehind = true }
local rare = { t = at + 5, skill = "mining", outcome = "gathered", subject = "Tin Vein",
    yield = { { itemID = 818, name = "Tigerseye", count = 1 } } }
local sample = { gathering = { plain, rare } }
local e = ns.JourneyRecap.Gather(sample, at, at + 10, {})
Eq(e.gatheringLead[1], plain, "the two records are eligible for the existing map ranking")
Eq(e.gatheringStory, rare, "the story selects the strong record instead of the routine detour")
local episode = ns.UI.JourneyText.PlanOuting(e, sample).episodes[e]
Check(episode and episode.records[1] == rare and episode.text:find("Tigerseye", 1, true),
    "the verified unusual receipt is the gathering outcome told")

Section("distinct blocked gathering nodes become an outing passage")
mock.now = mock.now + 90
local contestStart = mock.now
ERR_CHEST_IN_USE, ERR_LOOT_GONE, ERR_OUT_OF_RANGE = "Occupied.", "Already emptied.", "Too far."
GetGameMessageInfo = function(id)
    return id == 1 and "ERR_CHEST_IN_USE" or id == 2 and "ERR_LOOT_GONE" or "ERR_OUT_OF_RANGE"
end
local function Node(name, guid, x)
    mock.now = mock.now + 5
    Move(x)
    mock.SetUnit("softinteract", { name = { name }, guid = guid })
end
local function Block(name, cast, spell, errorID, message, errorFirst)
    Cast(name, cast, spell)
    if errorFirst then mock.fire("UI_ERROR_MESSAGE", errorID, message) end
    mock.fire("UNIT_SPELLCAST_FAILED", "player", cast, spell)
    if not errorFirst then mock.fire("UI_ERROR_MESSAGE", errorID, message) end
    return Last()
end
local function Competition(from, to)
    local scope = ns.JourneyRecap.Gather(j, from or contestStart, to or mock.now + 1, {}, nil, true)
    local plan = ns.UI.JourneyText.PlanOuting(scope, j)
    local stories = {}
    for _, story in ipairs(plan.stories[scope]) do
        if story.id and story.id:match("^gathering%-competition:") then stories[#stories + 1] = story end
    end
    return stories
end
local firstVein, secondVein = "GameObject-0-10-0-22-1731-50", "GameObject-0-10-0-22-1731-51"
Node("Copper Vein", firstVein, 3600)
local busy = Block("Copper Vein", "busy-before-failure", MINE, 1, ERR_CHEST_IN_USE, true)
Check((G.Details(busy) or ""):find("already being worked", 1, true), "the matching in-use report was lost")
Block("Copper Vein", "same-node-retry", MINE, 1, ERR_CHEST_IN_USE)
Eq(#Competition(), 0, "one vein retried twice became two contested veins")

Node("Copper Vein", secondVein, 3601)
local secondAttempt = mock.now
local mixed = Block("Copper Vein", "gone-after-failure", MINE, 2, ERR_LOOT_GONE)
local ledger = G.Details(mixed) or ""
Check(ledger:find("a vein that was already being worked", 1, true)
    and ledger:find("a vein that had already been mined", 1, true), "the map ledger conflated both veins")
local contest = Competition()[1]
Check(contest and contest.at == secondAttempt and contest.text:find("I kept finding veins", 1, true)
    and contest.text:find("already been mined", 1, true), "two distinct veins in one spot lost the mixed outcome in the outing")
Eq(#Competition(secondAttempt), 0, "a previous reading's vein was counted again")

Section("ordinary errors and one's own harvest give no evidence of competition")
local contrast = mock.now + 1
Node("Briarthorn", HERB, 3700)
local ordinary = Block("Briarthorn", "range", HERBALISM, 3, ERR_OUT_OF_RANGE)
Check(not ordinary.contests, "a range error became a contested herb")
Cast("Briarthorn", "own-herb", HERBALISM)
Complete("own-herb", HERBALISM)
local own = Block("Briarthorn", "own-node-empty", HERBALISM, 2, ERR_LOOT_GONE)
Check(not (G.Details(own) or ""):find("already been picked", 1, true), "one's own harvest was recorded as competition")
Node("Briarthorn", nil, 3750)
local unverifiable = Block("Briarthorn", "missing-node", HERBALISM, 1, ERR_CHEST_IN_USE)
Check(not unverifiable.contests, "a cast without a node GUID recorded a contest")
Node("Briarthorn", "GameObject-0-10-0-22-1620-60", 3800)
Cast("Briarthorn", "stale-error", HERBALISM)
mock.fire("UNIT_SPELLCAST_FAILED", "player", "stale-error", HERBALISM)
mock.now = mock.now + 2
mock.fire("UI_ERROR_MESSAGE", 1, ERR_CHEST_IN_USE)
Check(not Last().contests, "a late unrelated error was tied to the failed herb cast")
Cast("Briarthorn", "prior-herb-cast", HERBALISM)
mock.fire("UNIT_SPELLCAST_FAILED", "player", "prior-herb-cast", HERBALISM)
Cast("Wooden Chest", "unrelated-cast", 100)
mock.fire("UI_ERROR_MESSAGE", 1, ERR_CHEST_IN_USE)
Check(not Last().contests, "another spell's error was tied to the earlier herb cast")
mock.SetUnit("target", { name = { "Briarthorn" }, guid = HERB })
local ambiguous = Block("Briarthorn", "ambiguous-herb", HERBALISM, 1, ERR_CHEST_IN_USE)
Check(not ambiguous.contests, "different same-named node GUIDs were treated as an exact target")
mock.SetUnit("target", nil)
Eq(#Competition(contrast), 0, "ordinary failures created a competition passage")

Section("herbalism uses the same evidence rules and time limit")
mock.now = mock.now + 650
local herbsStart = mock.now
Node("Briarthorn", "GameObject-0-10-0-22-1620-61", 3850)
Block("Briarthorn", "herb-one", HERBALISM, 2, ERR_LOOT_GONE, true)
mock.now = mock.now + 650
Node("Earthroot", "GameObject-0-10-0-22-1619-62", 3900)
Block("Earthroot", "herb-two", HERBALISM, 2, ERR_LOOT_GONE)
Eq(#Competition(herbsStart), 0, "herbs on distant parts of the outing were joined")
Node("Earthroot", "GameObject-0-10-0-22-1619-63", 3960)
Block("Earthroot", "herb-three", HERBALISM, nil, ERR_LOOT_GONE)
local herbs = Competition(herbsStart)
Check(#herbs == 1 and herbs[1].text == "I kept finding herbs that had already been picked.",
    "the repeated herbs did not read as one first-person passage")

Section("the vein passage appears in Your Diary and Copy")
j.segments[#j.segments + 1] = J.Pack({ kind = "stop", from = contestStart, to = secondAttempt + 30,
    mapID = mock.mapID, x = 0.4, y = 0.6, r = 20, seconds = secondAttempt + 30 - contestStart,
    subZone = mock.subZone, levelFrom = 18, levelTo = 18 })
j.sittings = ns.Sittings.Lines({ { from = contestStart, to = secondAttempt + 30 } })
J.Touch()
ns.UI.ShowJournal(nil, "journey")
Check(ns.UI.YourDiary.OpenOutingAt(secondAttempt), "the recorded mining outing opens")
local page = ns.UI.JourneyPage()
local found
for _, row in ipairs(page.items) do
    if row.readBlock and row.readBlock:match("^story") and row.text:find(contest.text, 1, true) then found = true end
end
Check(found, "the blocked veins are missing from the visible diary passage")
local popupShow = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = popupShow(...)
    dialog.EditBox = CreateFrame("EditBox")
    return dialog
end
local copy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
copy.action()
StaticPopup_Show = popupShow
local copied = mock.popups[#mock.popups].EditBox:GetText()
Check(copied:find(contest.text, 1, true), "Copy lost the blocked veins passage")
ns.UI.YourDiary.ClearOutingCopy()

Section("a companion's repeated mining reads as one witnessed passage")
mock.now = mock.now + 40 * 60
mock.mapID, mock.zone = 1412, "Mulgore"
mock.groupSize = 3
mock.SetUnit("party1", F.STRANGER)
mock.SetUnit("party2", F.Like(F.PUG, { visible = false }))
ns._test.SettleGroup()
mock.fire("GROUP_ROSTER_UPDATE")
local miningStart = mock.now
local function CompanionCast(cast, spell, unit, event)
    mock.now = mock.now + 3
    mock.fire(event or "UNIT_SPELLCAST_SUCCEEDED", unit or "party1", cast, spell or MINE)
end
local function CompanionStories(from, to)
    local scope = ns.JourneyRecap.Gather(j, from, to or mock.now + 1, {}, nil, true)
    local plan = ns.UI.JourneyText.PlanOuting(scope, j)
    local stories = {}
    for _, story in ipairs(plan.stories[scope]) do
        if story.id and story.id:match("^companion%-gathering:") then stories[#stories + 1] = story end
    end
    return stories
end

CompanionCast("first-mining")
CompanionCast("first-mining")
CompanionCast("failed-mining", MINE, "party1", "UNIT_SPELLCAST_FAILED")
CompanionCast("mining-far-away", MINE, "party2")
CompanionCast("second-mining")
local secondMining = mock.now
Eq(#CompanionStories(miningStart), 0, "isolated, duplicated or unobserved actions made a mining passage")
CompanionCast("third-mining")
local miningAt = mock.now
local stories = CompanionStories(miningStart)
local miningWords = "I saw Bram Redfen mine " .. ns.UI.JourneyText.Glue("three times") .. " in Mulgore."
Eq(#stories, 1, "three successful nearby mining casts did not make one passage")
Eq(stories[1].text, miningWords, "the diary lost the observer, the companion, the count or the place")
Eq(stories[1].at, miningAt, "the passage did not follow the last observation")
Eq(stories[1].person, F.STRANGER.guid, "the passage lost the connection to the companion")
Eq(#stories[1].records, 3, "the passage lost the observations that support its count")
Eq(#CompanionStories(secondMining), 0, "a selected reading counted mining before its start")

j.segments[#j.segments + 1] = J.Pack({ kind = "stop", from = miningStart, to = miningAt + 30,
    mapID = mock.mapID, x = 0.4, y = 0.6, r = 20, seconds = miningAt + 30 - miningStart,
    subZone = mock.subZone, levelFrom = 18, levelTo = 18 })
j.sittings = ns.Sittings.Lines({ { from = miningStart, to = miningAt + 30 } })
mock.now = miningAt + 31
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(miningAt), "the companion mining outing opens")
page = ns.UI.JourneyPage()
found = false
for _, row in ipairs(page.items) do
    if row.readBlock and row.readBlock:match("^story") and row.text:find(miningWords, 1, true) then found = true end
end
Check(found, "the companion's mining is missing from the visible diary")
StaticPopup_Show = function(...)
    local dialog = popupShow(...)
    dialog.EditBox = CreateFrame("EditBox")
    return dialog
end
copy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
copy.action()
StaticPopup_Show = popupShow
copied = mock.popups[#mock.popups].EditBox:GetText()
Check(copied:find(miningWords, 1, true), "Copy lost the companion's mining passage")
ns.UI.YourDiary.ClearOutingCopy()

Section("a personally attributed vein does not inflate the companion's cast count")
mock.SetUnit("target", F.STRANGER)
local observedVein = "GameObject-0-10-0-22-1731-98"
Node("Copper Vein", observedVein, 400)
local attributed = Block("Copper Vein", "companion-working", MINE, 1, ERR_CHEST_IN_USE)
Check(G.SetContestPlayer(attributed, observedVein, F.STRANGER.guid), "the manual vein attribution can be recorded")
Check(Competition(miningStart)[1].text:find("I tried to mine a vein while Bram Redfen was working it.", 1, true),
    "the summary obscured the encounter at the vein")
Eq(CompanionStories(miningStart)[1].text, miningWords, "the manual attribution changed the observed cast count")
local namedHerb = "GameObject-0-10-0-22-1622-99"
local herbStart = mock.now + 1
Node("Briarthorn", namedHerb, 1)
local attributedHerb = Block("Briarthorn", "companion-picked", HERBALISM, 2, ERR_LOOT_GONE)
Check(G.SetContestPlayer(attributedHerb, namedHerb, F.STRANGER.guid), "the depleted herb can be attributed")
Eq(Competition(herbStart)[1].text, "I tried to pick a herb Bram Redfen had already gathered.",
    "the account puts the other player's harvest before the recorded attempt")
mock.SetUnit("target", nil)

Section("a different zone, skill or later burst cannot fill the missing observation")
mock.now = mock.now + 40 * 60
local separateStart = mock.now
CompanionCast("mining-mulgore-one")
CompanionCast("mining-mulgore-two")
CompanionCast("picking-mulgore", HERBALISM)
mock.mapID, mock.zone = 1413, "The Barrens"
CompanionCast("mining-barrens-one")
CompanionCast("mining-barrens-two")
mock.now = mock.now + 11 * 60
CompanionCast("mining-barrens-later")
Eq(#CompanionStories(separateStart), 0, "separate activities became one gathering burst")
for i = 1, 6 do CompanionCast("picking-barrens-" .. i, HERBALISM) end
stories = CompanionStories(separateStart)
Eq(#stories, 1, "the same companion evidence did not work for herbalism")
Eq(stories[1].text, "I saw Bram Redfen gather herbs " .. ns.UI.JourneyText.Glue("six times") .. " in The Barrens.",
    "herbalism lost its activity or borrowed mining's count")

Section("companion ore receipts name what came away from one gathering stretch")
mock.now = mock.now + 40 * 60
mock.mapID, mock.zone, mock.subZone = 1412, "Mulgore", "Red Rocks"
local oreStart = mock.now
LOOT_ITEM, LOOT_ITEM_MULTIPLE = "%s receives loot: %s.", "%s receives loot: %sx%d."
local function CompanionLoot(item, amount, line, actor)
    local text = LOOT_ITEM_MULTIPLE:format("Bram Redfen", item, amount)
    mock.fire("CHAT_MSG_LOOT", text, "", nil, nil, nil, nil, nil, nil, nil, nil, line, actor)
end
local iron, mithril, gold = "|Hitem:2772|h[Iron Ore]|h", "|Hitem:3858|h[Mithril Ore]|h", "|Hitem:2776|h[Gold Ore]|h"
CompanionLoot(iron, 2, 201, F.STRANGER.guid)
CompanionLoot(iron, 2, 201, F.STRANGER.guid)
CompanionLoot(iron, 50, 202, F.PUG.guid)
CompanionLoot(iron, 50, 203, nil)
CompanionLoot(iron, 50, nil, F.STRANGER.guid)
CompanionLoot("|Hitem:3575|h[Iron Bar]|h", 50, 204, F.STRANGER.guid)
mock.now = mock.now + 540
CompanionLoot(iron, 5, 205, F.STRANGER.guid)
Eq(#CompanionStories(oreStart), 0, "duplication, remote loot or a bar made the stretch worth a passage")
mock.now = mock.now + 120
CompanionLoot(mithril, 4, 206, F.STRANGER.guid)
CompanionLoot(gold, 2, 207, F.STRANGER.guid)
local oreEnd = mock.now
mock.subZone = "The Golden Plains"
CompanionLoot(iron, 30, 208, F.STRANGER.guid)
local oreStories = CompanionStories(oreStart)
local Count = ns.UI.JourneyText.Count
local oreWords = "In Red Rocks, I saw Bram Redfen pick up " .. Count(7, "Iron Ore") .. ", " .. Count(4, "Mithril Ore")
    .. " and " .. Count(2, "Gold Ore") .. "."
Eq(#oreStories, 1, "the ore receipts did not make one passage without cast evidence")
Eq(oreStories[1].text, oreWords, "the ore passage lost quantities, included other loot or named the wrong place")
Eq(#oreStories[1].records, 4, "the passage is not backed by exactly the four matching receipts")

j.segments[#j.segments + 1] = J.Pack({ kind = "stop", from = oreStart, to = oreEnd + 30,
    mapID = mock.mapID, x = 0.4, y = 0.6, r = 20, seconds = oreEnd + 30 - oreStart,
    subZone = "Red Rocks", levelFrom = 18, levelTo = 18 })
j.sittings = ns.Sittings.Lines({ { from = oreStart, to = oreEnd + 30 } })
mock.now = oreEnd + 31
J.Touch()
ns.UI.RefreshJourneyPage(false)
Check(ns.UI.YourDiary.OpenOutingAt(oreEnd), "the outing with companion ore opens")
page, found = ns.UI.JourneyPage(), false
for _, row in ipairs(page.items) do
    if row.readBlock and row.readBlock:match("^story") and row.text:find(oreWords, 1, true) then found = true end
end
Check(found, "the companion's ore is missing from the visible diary")
StaticPopup_Show = function(...)
    local dialog = popupShow(...)
    dialog.EditBox = CreateFrame("EditBox")
    return dialog
end
copy = assert(ns.UI.YourDiary.OutingCopyItem(page, page.recap.entries[page.open]))
copy.action()
StaticPopup_Show = popupShow
copied = mock.popups[#mock.popups].EditBox:GetText()
Check(copied:find(oreWords, 1, true), "Copy lost the companion's ore passage")
ns.UI.YourDiary.ClearOutingCopy()

Section("a lone receipt does not replace a supported mining passage")
mock.now = mock.now + 40 * 60
local mixedStart = mock.now
for i = 1, 3 do CompanionCast("mixed-mining-" .. i) end
CompanionLoot(iron, 1, 211, F.STRANGER.guid)
local mixedCast = CompanionStories(mixedStart)[1]
Eq(mixedCast.text, miningWords, "a lone ore receipt replaced the witnessed mining")
CompanionLoot(iron, 1, 212, F.STRANGER.guid)
CompanionLoot(iron, 1, 213, F.STRANGER.guid)
local mixedStories = CompanionStories(mixedStart)
Eq(#mixedStories, 1, "corresponding cast and receipt stretches wrote two passages")
Eq(mixedStories[1].text, "In The Golden Plains, I saw Bram Redfen pick up " .. Count(3, "Iron Ore") .. ".",
    "an independently supported ore stretch did not replace the cast summary")
Check(ns.JournalMemories.SetEncounterNote(ns.ownGUID, { ref = mixedCast.id, at = mixedCast.at }, "The pack was heavy."),
    "the witnessed mining can carry a handwritten note")
Eq(#CompanionStories(mixedStart), 2, "ore receipts displaced the cast passage with a handwritten note")

Section("forgetting a companion removes the observations and their diary support")
local source = ns.History.Ref(stories[1].records[1])
ns.ForgetEverywhere(F.STRANGER.guid)
Eq(#CompanionStories(separateStart), 0, "a forgotten companion still had a gathering passage")
Check(ns.History.IsErased(ns.ownGUID, source), "a forgotten gathering source was still available to the diary")
Eq(#CompanionStories(oreStart), 0, "a forgotten companion still had an ore passage")

Section("an early gather receipt can be reconciled against a fuller snapshot")
mock.now = mock.now + 40 * 60
Node("Copper Vein", VEIN, 400)
Cast("Copper Vein", "early-ore-receipt", MINE)
Complete("early-ore-receipt", MINE)
Offer({ { link = ORE, sources = { VEIN, 1 } } })
Receive(ORE, 2, 301)
Receive(ORE, 2, 301)
local early = Last()
Eq(#early.yield, 0, "the provisional offer has not yet committed either unit")
Offer({ { link = ORE, sources = { VEIN, 2 } } }, "LOOT_OPENED")
Eq(early.yield[1].count, 2, "the later snapshot reconciles the rest of the original receipt")
Offer({ { link = ORE, sources = { VEIN, 3 } } }, "LOOT_OPENED")
Eq(early.yield[1].count, 2, "a replayed receipt and a larger offer cannot add a third item")
mock.fire("LOOT_CLOSED")

mock.now = mock.now + 10
local quietVein = "GameObject-0-10-0-22-1731-98"
Node("Copper Vein", quietVein, 465)
Cast("Copper Vein", "anonymous-ore-receipt", MINE)
Complete("anonymous-ore-receipt", MINE)
Offer({ { link = ORE, sources = { quietVein, 1 } } })
Receive(ORE)
Receive(ORE, nil, mock.secret(303))
local anonymous = Last()
Offer({ { link = ORE, sources = { quietVein, 2 } } }, "LOOT_OPENED")
Eq(anonymous.yield[1].count, 1, "an anonymous replay cannot fill a later increase in the offer")
Receive(ORE)
Eq(anonymous.yield[1].count, 2, "a receipt with room in the verified offer still counts without a line ID")
mock.fire("LOOT_CLOSED")

mock.now = mock.now + 10
local smallerVein = "GameObject-0-10-0-22-1731-99"
Node("Copper Vein", smallerVein, 530)
Cast("Copper Vein", "mixed-ore-receipt", MINE)
Complete("mixed-ore-receipt", MINE)
Offer({ { link = ORE, sources = { smallerVein, 1 } } })
Receive(ORE, 2, 302)
local mixed = Last()
Offer({ { link = ORE, sources = { smallerVein, 1, VEIN, 1 } } }, "LOOT_OPENED")
Eq(Material(mixed, 2770), nil, "a conflicting source cannot reconcile the receipt")
mock.fire("LOOT_CLOSED")
Offer({ { link = ORE, sources = { smallerVein, 2 } } }, "LOOT_OPENED")
Eq(Material(mixed, 2770), nil, "an old receipt does not carry into a new window")

local function BeginVein(cast, spawn, x)
    mock.now = mock.now + 1
    Node("Copper Vein", spawn, x)
    Cast("Copper Vein", cast, MINE)
    Complete(cast, MINE)
    return Last()
end

Section("own receipts can precede their slots in the active gathering window")
mock.now = mock.now + 40 * 60
local lateVein = "GameObject-0-10-0-22-1731-101"
local late = BeginVein("offer-empty-ready", lateVein, 610)
Offer({})
Receive(ORE, 2)
Receive(ORE, 2, mock.secret(304))
Eq(#late.yield, 0, "an early receipt does not prove a source on its own")
Offer({ { link = ORE, sources = { lateVein, 2 } } }, "LOOT_OPENED")
Eq(Material(late, 2770) and Material(late, 2770).count, 2, "the opening snapshot matches a receipt held from empty READY")
Offer({ { link = ORE, sources = { lateVein, 3 } } }, "LOOT_OPENED")
Eq(Material(late, 2770).count, 2, "a provisional anonymous replay cannot fill later extra capacity")
mock.fire("LOOT_CLOSED")

local secondVein = "GameObject-0-10-0-22-1731-102"
local otherSlot = BeginVein("offer-missing-slot", secondVein, 700)
Offer({ { link = ORE, sources = { secondVein, 1 } } })
Receive(STONE, 1, 305)
Receive(STONE, 1, 305)
Offer({ { link = ORE, sources = { secondVein, 1 } }, { link = STONE, sources = { secondVein, 2 } } }, "LOOT_OPENED")
Eq(Material(otherSlot, 2835) and Material(otherSlot, 2835).count, 1, "a late slot matches a distinct receipt once")
Eq(Material(otherSlot, 2770), nil, "the other verified offer does not prove any pickup")
mock.fire("LOOT_CLOSED")

local closed = BeginVein("offer-close-before-open", secondVein, 800)
Offer({})
Receive(ORE, nil, 306)
mock.fire("LOOT_CLOSED")
Offer({ { link = ORE, sources = { secondVein, 1 } } }, "LOOT_OPENED")
Eq(Material(closed, 2770), nil, "a closed provisional window cannot pass its receipt to a fresh opening")
mock.fire("LOOT_CLOSED")

local openBag = BeginVein("offer-container-before-open", secondVein, 900)
Offer({})
Receive(ORE, nil, 307)
mock.loot = { { link = ORE, sources = { secondVein, 1 } } }
mock.fire("LOOT_OPENED", true, true)
mock.fire("LOOT_OPENED", true, false)
Eq(Material(openBag, 2770), nil, "an item-container opening discards any provisional receipt")
mock.fire("LOOT_CLOSED")

Section("a readable own receipt can only count in one loot window")
local replayVein = "GameObject-0-10-0-22-1731-103"
local recorded = BeginVein("receipt-original-window", replayVein, 1000)
Offer({ { link = ORE, sources = { replayVein, 1 } } })
Receive(ORE, nil, 308)
mock.fire("LOOT_CLOSED")
local nextWindow = BeginVein("receipt-next-window", replayVein, 1000)
Offer({ { link = ORE, sources = { replayVein, 1 } } }, "LOOT_OPENED")
Receive(ORE, nil, 308)
Eq(Material(recorded, 2770).count, 1, "replaying a receipt after reopening cannot add a second pickup")
Receive(ORE, nil, 309)
Eq(Material(nextWindow, 2770).count, 2, "a separately identified receipt still matches the new window")
mock.fire("LOOT_CLOSED")

Section("an unrelated window can close before the gathering offer opens")
local trackedVein = "GameObject-0-10-0-22-1731-104"
local chest = "GameObject-0-10-0-22-1732-01"
local keepsake = "|cff0070dd|Hitem:99003|h[Old Keepsake]|h|r"
local stillGathering = BeginVein("offer-after-unrelated-closure", trackedVein, 1100)
Offer({ { link = keepsake, sources = { chest, 1 } } })
Offer({ { link = keepsake, sources = { chest, 1 } } }, "LOOT_OPENED")
Receive(keepsake, nil, 310)
Eq(Last().skill, "loot", "the unrelated chest has its own outdoor record")
mock.fire("LOOT_CLOSED")
mock.now = mock.now + 1
Offer({ { link = ORE, sources = { trackedVein, 1 } } })
Offer({ { link = ORE, sources = { trackedVein, 1 } } }, "LOOT_OPENED")
Receive(ORE, nil, 311)
mock.fire("LOOT_CLOSED")
local copper = Material(stillGathering, 2770)
Eq(copper and copper.count, 1, "the same cast still receives the separately verified ore")

Section("the next mining cast leaves the previous closed window's receipt grace intact")
local firstVein = "GameObject-0-10-0-22-1731-105"
local nextVein = "GameObject-0-10-0-22-1731-106"
local awaitingCopper = BeginVein("offer-before-next-cast", firstVein, 1400)
Offer({ { link = ORE, sources = { firstVein, 1 } } }, "LOOT_OPENED")
mock.fire("LOOT_CLOSED")
mock.now = mock.now + 1
Move(1550)
mock.SetUnit("softinteract", { name = { "Copper Vein" }, guid = nextVein })
Cast("Copper Vein", "cast-during-receipt-grace", MINE)
Receive(ORE, nil, 312)
local priorCopper = Material(awaitingCopper, 2770)
Eq(priorCopper and priorCopper.count, 1, "the late receipt credits the first vein once")
Complete("cast-during-receipt-grace", MINE)
local newHarvest = Last()
Offer({ { link = ORE, sources = { nextVein, 1 } } }, "LOOT_OPENED")
Receive(ORE, nil, 312)
Eq(Material(newHarvest, 2770), nil, "the same receipt cannot credit the next cast")
Receive(ORE, nil, 313)
mock.fire("LOOT_CLOSED")
Eq(Material(newHarvest, 2770).count, 1, "the next cast receives its own ore")

Section("an unreadable loot link cannot hide a contradictory gathering source")
local unreadable = BeginVein("offer-hidden-item-source", firstVein, 1750)
Offer({ { link = ORE, sources = { firstVein, 1 } } })
Receive(ORE, nil, 314)
Offer({ { link = mock.secret(ORE), sources = { nextVein, 1 } } }, "LOOT_OPENED")
mock.fire("LOOT_CLOSED")
Eq(Material(unreadable, 2770), nil, "the readable contradictory source disqualifies the early receipt")

Section("a changed gathering slot cannot credit the old source")
local changedOffer = BeginVein("offer-source-changed", firstVein, 1960)
Offer({ { link = ORE, sources = { firstVein, 1 } } }, "LOOT_OPENED")
mock.loot[1].sources = { nextVein, 1 }
mock.fire("LOOT_SLOT_CHANGED", 1)
Receive(ORE, nil, 315)
mock.fire("LOOT_CLOSED")
Eq(Material(changedOffer, 2770), nil, "changing to a different source invalidates the slot")

local sameSource = BeginVein("offer-same-source-count-changed", firstVein, 2200)
Offer({ { link = ORE, sources = { firstVein, 1 } } }, "LOOT_OPENED")
mock.loot[1].sources[2] = 2
mock.fire("LOOT_SLOT_CHANGED", 1)
Receive(ORE, 2, 316)
mock.fire("LOOT_CLOSED")
Eq(Material(sameSource, 2770).count, 2, "a compatible slot change retains source and supplies the updated quantity")

Section("an opened gathering slot can get its receipt before the quantity becomes readable")
local delayedAmount = BeginVein("offer-hidden-amount", firstVein, 2400)
Offer({ { link = ORE, sources = { firstVein, mock.secret(1) } } }, "LOOT_OPENED")
Receive(ORE, nil, 317)
Eq(Material(delayedAmount, 2770), nil, "the receipt remains uncredited while quantity is unreadable")
mock.loot[1].sources[2] = 1
mock.fire("LOOT_SLOT_CHANGED", 1)
local delayedCopper = Material(delayedAmount, 2770)
Eq(delayedCopper and delayedCopper.count, 1, "the readable quantity verifies the original receipt")
Receive(ORE, nil, 317)
mock.fire("LOOT_CLOSED")
Eq(Material(delayedAmount, 2770).count, 1, "a replay cannot spend the original receipt again")

local differentSource = BeginVein("offer-hidden-amount-contradicted", firstVein, 2580)
Offer({ { link = ORE, sources = { firstVein, mock.secret(1) } } }, "LOOT_OPENED")
Receive(ORE, nil, 318)
mock.loot[1] = { link = mock.secret(ORE), sources = { nextVein, 1 } }
mock.fire("LOOT_SLOT_CHANGED", 1)
mock.loot[1] = { link = ORE, sources = { firstVein, 1 } }
mock.fire("LOOT_SLOT_CHANGED", 1)
mock.fire("LOOT_CLOSED")
Eq(Material(differentSource, 2770), nil, "a contradicted slot cannot reinstate the original receipt")

local brieflyHidden = BeginVein("offer-hidden-amount-then-slot", firstVein, 2740)
Offer({ { link = ORE, sources = { firstVein, mock.secret(1) } } }, "LOOT_OPENED")
mock.loot[1] = { link = mock.secret(ORE), sources = {} }
mock.fire("LOOT_SLOT_CHANGED", 1)
Receive(ORE, nil, 319)
mock.loot[1] = { link = ORE, sources = { firstVein, 1 } }
mock.fire("LOOT_SLOT_CHANGED", 1)
mock.fire("LOOT_CLOSED")
local recovered = Material(brieflyHidden, 2770)
Eq(recovered and recovered.count, 1, "a briefly unreadable slot can still verify its pending receipt")

Section("opening an outdoor window rechecks the source of its rare offer")
mock.now = mock.now + 30
local beforeOutdoor = #G.List(j)
local oldChest, newChest = "GameObject-0-10-0-22-1732-71", "GameObject-0-10-0-22-1732-72"
for i, early in ipairs({ false, true }) do
    mock.SetUnit("softinteract", { name = { "Sealed Chest" }, guid = oldChest })
    Offer({ { link = keepsake, sources = { oldChest, 1 } } })
    if early then
        Receive(keepsake, nil, 319 + i)
        Eq(#G.List(j), beforeOutdoor, "an early receipt waits for the opening source check")
    end
    mock.SetUnit("softinteract", { name = { "Weathered Chest" }, guid = newChest })
    Offer({ { link = keepsake, sources = { newChest, 1 } } }, "LOOT_OPENED")
    if not early then Receive(keepsake, nil, 319 + i) end
    mock.fire("LOOT_CLOSED")
    Eq(#G.List(j), beforeOutdoor, "the conflicting window cannot attribute the receipt to the old chest")
end

mock.SetUnit("softinteract", { name = { "Sealed Chest" }, guid = oldChest })
Offer({ { link = keepsake, sources = { oldChest, 1 } } })
Receive(keepsake, nil, 322)
Offer({ { link = keepsake, sources = { oldChest, 1 } } }, "LOOT_OPENED")
Eq(#G.List(j), beforeOutdoor + 1, "a compatible opening settles the early receipt")
mock.fire("LOOT_CLOSED")
Check(G.Summary(Last()):find("Sealed Chest", 1, true), "a compatible source still names its chest in the diary")
