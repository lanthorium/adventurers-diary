local T = ...
local mock, F = T.mock, T.F
local Section, Check, Eq = T.Section, T.Check, T.Eq
local candidates, hooks = {}, {}
_G.GetMasterLootCandidate = function(slot, index) return candidates[slot] and candidates[slot][index] end
_G.GiveMasterLoot = function() end
_G.LootSlot = function() end
_G.hooksecurefunc = function(name, callback) hooks[name] = callback end
_G.LOOT_ITEM_SELF = "You receive loot: %s."
_G.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
_G.LOOT_ITEM = "%s receives loot: %s."
local ns = T.Load()
local History = ns.CreatureHistory
local base = mock.now

mock.SetUnit("player", F.SELF)
mock.fire("ADDON_LOADED", ns.addonName)
ns.TouchOwnCharacter()
local route = ns.Journey.Begin(F.SELF.guid, base - 600, 5)
ns.Rares.Add(route, "Briarback", 991, "rare", base - 400, { mapID = 10 })
local death = ns.Deaths.RecordOwn(base - 300, { mapID = 10 }, "world")
ns.Deaths.Confirm(death, { source = "recap", npcID = 991, name = "Briarback" })
ns.Instances.New({ instanceID = 36, name = "Mire Vault", endedAt = base - 100, startedAt = base - 200,
    pulls = { { id = 2741, name = "Vault Keeper", start = base - 180, stop = base - 150, killed = true } } })
local groupRare = { npcID = 992, name = "Ashglow", kind = "rareelite", time = base - 300 }
ns.Sessions.New({ endedAt = base - 200, startedAt = base - 350, participants = {
    [F.FRIEND.guid] = { rares = { groupRare } }, [F.GARRICK.guid] = { rares = { groupRare } },
} })
ns.db.creatureHistory.seeded = nil
ns.SaveDB()
mock.fire("ADDON_LOADED", ns.addonName)
mock.fire("PLAYER_LOGIN")
ns.db.settings.introSeen = true

local function Profile(key)
    for _, profile in ipairs(History.List()) do if profile.key == key then return profile end end
end

local function Unit(id, spawn, name, rank, dead)
    return { guid = ("Creature-0-1-2-3-%d-%s"):format(id, spawn), name = { name },
        classification = rank, dead = dead, isPlayer = false, hostile = true }
end

_G.UnitIsDeadOrGhost = function(unit)
    if unit == "player" then return mock.dead or mock.ghost end
    return mock.units[unit] and mock.units[unit].dead
end
_G.GetLootSlotInfo = function(slot)
    local item = mock.loot[slot]
    if item then return item.icon, nil, nil, nil, nil, item.locked == true, item.quest end
end
local function Drop(item, sources)
    return { link = ("|cffffffff|Hitem:%d:0|h[Find %d]|h|r"):format(item, item),
        icon = 13000 + item, sources = sources }
end

Section("Saved evidence fills older dates without turning rolls into drops")
local briar = Profile(991)
Eq(#briar.encounters, 2, "the old rare kill and death both carried forward")
Eq(briar.encounters[1].kind, "kill", "the oldest observed kill comes first")
Eq(briar.encounters[2].time, base - 300, "the death keeps its recorded date")
Eq(#Profile(992).encounters, 1, "the same group rare was not counted twice")
local oldBoss = Profile("encounter:36:2741")
Eq(oldBoss.encounters[1].kind, "kill", "a named boss pull has its own profile")
Check(oldBoss.portrait or oldBoss.displayID, "the saved boss has game art")
Eq(oldBoss.encounters[1].loot, nil, "no items are invented for a historical boss")
mock.fire("PLAYER_LOGIN")
Eq(#briar.encounters, 2, "reloading does not import the same history twice")

Section("Exact corpse sources retain drops and counts across encounters")
local wolf = Unit(991, "1", "Briarback", "rare", true)
local bat = Unit(994, "2", "Grayshore Bat", "normal", true)
local living = Unit(995, "3", "Watchful Sentry", "normal", false)
mock.SetUnit("target", wolf)
mock.SetUnit("nameplate1", bat)
mock.SetUnit("nameplate2", living)
mock.fire("PARTY_KILL", F.SELF.guid, wolf.guid)
mock.fire("PARTY_KILL", F.SELF.guid, wolf.guid)
Eq(#briar.encounters, 3, "repeated kill event identifies the same corpse")
local row = briar.encounters[3]
mock.loot = {
    Drop(46, { wolf.guid, 2, bat.guid, 1, living.guid, 1, "GameObject-0-1-2-3-12-1", 1 }),
    Drop(46, { wolf.guid, 1 }),
    Drop(47, { mock.secret(wolf.guid), 1, bat.guid, mock.secret(1) }),
}
mock.fire("LOOT_OPENED", false, false)
Eq(#briar.encounters, 3, "opening the wolf's corpse adds loot to the kill")
Eq(#row.loot, 1, "secret items are skipped")
Eq(row.loot[1].count, 3, "source counts sum across slots")
Eq(row.loot[1].icon, 13046, "the icon is taken from the client")
Eq(Profile(994).encounters[1].kind, "loot", "a dead creature can supply a loot-only encounter")
Eq(Profile(994).encounters[1].loot[1].count, 1, "area loot is attributed to its actual source")
Eq(Profile(995), nil, "live pickpocket sources never qualify")
mock.loot = { Drop(46, { wolf.guid, 1 }) }
mock.fire("LOOT_OPENED", true, false)
Eq(row.loot[1].count, 3, "reopening a partial corpse does not erase or multiply a drop")
mock.loot = { Drop(48, { wolf.guid, 1 }) }
mock.fire("LOOT_OPENED", false, true)
Eq(#row.loot, 1, "item-container loot cannot supply a creature drop")

mock.fire("UNIT_SPELLCAST_SENT", "player", "Briarback", "Cast-Skin1", 8613)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-Skin1", 8613)
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_CLOSED")
Eq(#row.loot, 1, "skinning the same corpse supplies no combat drops")

local nextWolf = Unit(991, "4", "Briarback", "rare", true)
mock.SetUnit("target", nextWolf)
mock.now = base + 60
mock.fire("PARTY_KILL", F.SELF.guid, nextWolf.guid)
Eq(#briar.encounters, 4, "another spawn gets another dated encounter")
Eq(briar.encounters[4].time, mock.now, "the new kill keeps its date")

Section("Confirmed deaths and surviving mapped fights keep their dates")
mock.now = mock.now + 60
ns.Fire("SD_DEATH_RECAP", { time = mock.now, where = { mapID = 10 } },
    { npcID = 991, name = "Briarback", source = "recap" })
Eq(briar.encounters[5].kind, "death", "a confirmed death joins the creature's history")
mock.now = mock.now + 60
local otherWolf = Unit(991, "5", "Briarback", "rare", false)
local kind = { npcID = 991, name = "Briarback", rank = "rare" }
ns.Fire("SD_FIGHT_SURVIVED", { t = mock.now, seconds = 130, mapID = 10, observedFight = true },
    { [nextWolf.guid] = kind, [otherWolf.guid] = kind })
Eq(#briar.encounters, 6, "a kill accounts for the matching spawn only")
Eq(briar.encounters[6].kind, "attempt", "the surviving second spawn retains its dated fight")

Section("A named boss token joins old pulls, new encounters and the actual corpse")
mock.inInstance = true
mock.fire("ZONE_CHANGED_NEW_AREA")
local boss = Unit(997, "7", "Vault Keeper", "worldboss", false)
mock.SetUnit("boss1", boss)
mock.fire("ENCOUNTER_START", 2741, "Vault Keeper")
local keeper = Profile(997)
Eq(Profile("encounter:36:2741"), nil, "the old boss profile is unified by the named boss token")
Eq(#keeper.encounters, 2, "start records a separate encounter")
Eq(keeper.encounters[2].kind, "attempt", "an open pull shows a fight")
local attemptRef = ns.History.Ref(keeper.encounters[2], "creatures")
Check(attemptRef, "the observed attempt has a stable owner-scoped reference")
mock.now = mock.now + 10
boss.dead = true
mock.fire("PARTY_KILL", F.SELF.guid, boss.guid)
mock.fire("ENCOUNTER_END", 2741, "Vault Keeper", 1, 5, 1)
mock.fire("BOSS_KILL", 2741, "Vault Keeper")
mock.loot = { Drop(52, { boss.guid, 1 }) }
mock.fire("LOOT_OPENED", false, false)
Eq(#keeper.encounters, 2, "only one encounter captures the pull, kill and loot")
Eq(keeper.encounters[2].kind, "kill", "the result upgrades the pull")
Eq(keeper.encounters[2].loot[1].link, mock.loot[1].link, "the actual boss drop attaches to the corpse")
local merged = ns.History.Resolve(ns.ownGUID, attemptRef)
Eq(merged and merged.record, keeper.encounters[2], "the original attempt resolves to its exact merged corpse")
Eq(ns.History.Resolve(F.GARRICK.guid, attemptRef), nil, "a different owner cannot resolve the merged occurrence")

local _, visit = ns.Instances.Inside()
local earlierPull = visit.pulls[#visit.pulls]
mock.now = mock.now + 5
mock.SetUnit("boss1", Unit(997, "8", "Vault Keeper", "worldboss", false))
mock.fire("ENCOUNTER_START", 2741, "Vault Keeper")
ns.Fire("SD_INSTANCE_PULL_RECORDED", visit, earlierPull)
mock.loot = { Drop(53, { boss.guid, 1 }) }
mock.fire("LOOT_OPENED", false, false)
Eq(#keeper.encounters, 3, "a late result for an earlier pull cannot take the new spawn")
Eq(keeper.encounters[2].loot[2].link, mock.loot[1].link, "the earlier corpse stays linked to its drop")
Eq(keeper.encounters[3].kind, "attempt", "the second pull still awaits a result")

mock.SetUnit("boss1", nil)
mock.now = mock.now + 10
mock.fire("ENCOUNTER_START", 2743, "Mire Warden")
mock.now = mock.now + 6
mock.fire("ENCOUNTER_END", 2743, "Mire Warden", 1, 5, 0)
mock.now = mock.now + 1
mock.fire("BOSS_KILL", 2743, "Mire Warden")
local warden = Profile("encounter:36:2743")
Eq(#warden.encounters, 2, "a definite boss defeat can be saved without guessing its pull")
Eq(warden.encounters[1].kind, "attempt", "the known failed attempt stays in history")
Eq(warden.encounters[2].kind, "kill", "the independent defeat has its own date")

Section("Creature encounters are attributed only to the observing character")
local reused = "Creature-0-0-0-0-2020-0A"
local identity = { npcID = 2020, name = "Copperfang" }
local ownerRow = History.Record(identity, { kind = "kill", me = ns.ownGUID, source = reused, time = mock.now })
local otherRow = History.Record(identity, { kind = "kill", me = F.GARRICK.guid, source = reused, time = mock.now })
Check(ownerRow ~= otherRow, "two owners' reports of one spawn do not merge")
local ownerRef = ns.History.Ref(ownerRow, "creatures")
Eq(ns.History.Resolve(ns.ownGUID, ownerRef).record, ownerRow, "the current owner sees its exact observation")
Eq(ns.History.Resolve(F.GARRICK.guid, ownerRef), nil, "the other book cannot borrow the observation")

Section("Creature loot credits require a receipt and an exact corpse slot")
mock.inInstance = false
mock.fire("ZONE_CHANGED_NEW_AREA")
mock.SetUnit("party1", F.FRIEND)
ns.Characters.ObserveUnit("party1")
local companion = ns.Characters.FullName(F.FRIEND.guid)
local scout = Unit(2100, "1", "Redbank Scout", "normal", true)
local another = Unit(2100, "3", "Redbank Scout", "normal", true)
local rival = Unit(2101, "2", "Redbank Runner", "normal", true)
mock.SetUnit("target", scout)
mock.SetUnit("mouseover", rival)
local selfDrop = Drop(200, { scout.guid, 2 })
local oldDrop = Drop(200, { another.guid, 1 })
local partyDrop = Drop(201, { scout.guid, 1 })
partyDrop.quest = true
selfDrop.quest = true
local disputed = Drop(202, { scout.guid, 1, rival.guid, 1 })
local function Receipt(line, id, guid)
    mock.fire("CHAT_MSG_LOOT", line, "", nil, nil, nil, nil, nil, nil, nil, nil, id, guid)
end
mock.now = mock.now + 60
History.Record({ npcID = 2100, name = "Redbank Scout" },
    { kind = "loot", time = mock.now - 300, me = F.SELF.guid, source = another.guid,
        loot = { { link = oldDrop.link, icon = oldDrop.icon, count = 1 } } })
mock.loot = { selfDrop, partyDrop, disputed }
mock.fire("LOOT_OPENED", false, false)
local scoutProfile = Profile(2100)
local current = scoutProfile.encounters[2]
Receipt(LOOT_ITEM_SELF_MULTIPLE:format(selfDrop.link, 2), 1001, F.SELF.guid)
Eq(current.lootReceipts, nil, "a receipt on its own is missing a cleared slot")
Eq(History.FieldNote(scoutProfile, ns.ownGUID), nil, "a visible drop alone does not appear in the field note")
mock.fire("LOOT_SLOT_CLEARED", 1)
Eq(current.lootReceipts and current.lootReceipts[1].count, 2, "the exact consumed stack was personally looted")
Receipt(LOOT_ITEM_SELF_MULTIPLE:format(selfDrop.link, 2), 1001, F.SELF.guid)
mock.fire("LOOT_SLOT_CLEARED", 1)
Receipt(LOOT_ITEM:format(companion, partyDrop.link), 1002, F.FRIEND.guid)
Eq(current.lootReceipts and #current.lootReceipts, 1, "party loot chat alone cannot credit a corpse")
candidates[2] = { companion }
if hooks.GiveMasterLoot then hooks.GiveMasterLoot(2, 1) end
mock.fire("LOOT_SLOT_CLEARED", 2)
Eq(current.lootReceipts and #current.lootReceipts, 1, "an award and clear still need a new receipt")
Receipt(LOOT_ITEM:format(companion, partyDrop.link), 1003, F.FRIEND.guid)
Eq(current.lootReceipts and current.lootReceipts[2].recipient, F.FRIEND.guid,
    "the intended party recipient actually received the source-linked award")
mock.fire("LOOT_SLOT_CLEARED", 3)
Receipt(LOOT_ITEM_SELF_MULTIPLE:format(disputed.link, 2), 1004, F.SELF.guid)
Eq(current.lootReceipts and #current.lootReceipts, 2, "a mixed slot leaves both creatures unattributed")
mock.fire("LOOT_CLOSED")

local sameItem = Drop(203, { scout.guid, 1 })
mock.loot = { sameItem, Drop(203, { rival.guid, 1 }) }
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
Receipt(LOOT_ITEM_SELF:format(sameItem.link), 1005, F.SELF.guid)
Eq(current.lootReceipts and #current.lootReceipts, 2, "two matching sources in one window stay unknown")
mock.fire("LOOT_CLOSED")

local detail = History.LootDetails and History.LootDetails(scoutProfile)
Eq(detail and #detail, 3, "the ledger has distinct personal, party and unknown groups")
Eq(detail and detail[1].items[1].count, 2, "receipt and sighting are the same two units")
Eq(detail and detail[2].items[1].link, partyDrop.link, "the party group preserves the exact item")
local oldCount
for _, item in ipairs(detail and detail[3].items or {}) do
    if item.link == oldDrop.link then oldCount = item.count end
end
Eq(oldCount, 1, "a different, historical corpse with the same item stays unknown")
Eq(History.FieldNote(scoutProfile, ns.ownGUID), ("I picked up Find 200 for a quest. %s came away with Find 201."):format(companion),
    "a noteworthy receipt names only its confirmed recipient")

mock.groupSize = 2
local groupedDrop = Drop(204, { scout.guid, 1 })
mock.loot = { groupedDrop }
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
Receipt(LOOT_ITEM_SELF:format(groupedDrop.link), 1006, F.SELF.guid)
Eq(#current.lootReceipts, 2, "in a group, a receipt and disappearing slot might be unrelated")
mock.fire("LOOT_CLOSED")
mock.fire("LOOT_OPENED", false, false)
hooks.LootSlot(1)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
Receipt(LOOT_ITEM_SELF:format(groupedDrop.link), 1007, F.SELF.guid)
Eq(current.lootReceipts[3] and current.lootReceipts[3].link, groupedDrop.link,
    "a chosen slot and a delayed receipt confirm the player's group loot")
local stale = Drop(205, { scout.guid, 1 })
mock.loot = { stale }
mock.fire("LOOT_OPENED", false, false)
hooks.LootSlot(1)
mock.fire("LOOT_SLOT_CLEARED", 1)
mock.fire("LOOT_CLOSED")
mock.fire("LOOT_READY", true)
Receipt(LOOT_ITEM_SELF:format(stale.link), 1008, F.SELF.guid)
Eq(#current.lootReceipts, 3, "a new loot transaction ends the preceding receipt tail")
stale.locked = true
mock.fire("LOOT_OPENED", false, false)
hooks.LootSlot(1)
mock.fire("LOOT_SLOT_CLEARED", 1)
Receipt(LOOT_ITEM_SELF:format(stale.link), 1009, F.SELF.guid)
Eq(#current.lootReceipts, 3, "a failed click on a locked slot is not a local pickup")
mock.fire("LOOT_CLOSED")
mock.groupSize = 0

Section("Creature field notes keep place, time and the character's point of view")
local place = "Redbank Ruins"
local scoutNote = { name = "Redbank Scout", encounters = {
    { time = base, kind = "kill", personal = true, me = F.SELF.guid, subZone = place },
    { time = base + 20, kind = "kill", me = F.SELF.guid, subZone = place },
    { time = base + 50, kind = "death", me = F.GARRICK.guid, subZone = place },
    { time = base + 60, kind = "kill", personal = true, me = F.GARRICK.guid, subZone = place },
} }
local function Note(profile) return History.FieldNote and History.FieldNote(profile, F.SELF.guid) end
Eq(Note(scoutNote), "I brought it down at Redbank Ruins.", "the personal victory puts the reader at the recorded place")
scoutNote.encounters[1].personal = nil
Eq(Note(scoutNote), nil, "uncredited defeats cannot become personal kills")
scoutNote.encounters[1].personal = true
local anotherKill = { time = base + ns.DAY, kind = "kill", personal = true, me = F.SELF.guid }
table.insert(scoutNote.encounters, anotherKill)
Eq(Note(scoutNote), "I brought it down.", "the latest personal victory can stand without a recorded place")
for i = 2, 4 do
    table.insert(scoutNote.encounters, { time = base + i * ns.DAY, kind = "kill", personal = true, me = F.SELF.guid })
end
Eq(Note(scoutNote), "I brought it down.", "the field note leaves repeated results to the dated history")
local returnNote = { name = "Redbank Scout", encounters = {
    { time = base, kind = "death", me = F.SELF.guid, subZone = "Dun Modr" },
    { time = base + ns.DAY, kind = "kill", personal = true, me = F.SELF.guid, subZone = "Dun Modr",
        source = scout.guid },
} }
Eq(Note(returnNote), "It slew me in Dun Modr.", "a routine later kill stays in the encounters")
returnNote.encounters[2].personal = nil
Eq(Note(returnNote), "It slew me in Dun Modr.", "a group kill cannot become a personal return")
returnNote.encounters[1].subZone = nil
returnNote.encounters[1].zone = "Elwynn Forest"
Eq(Note(returnNote), "It slew me in Elwynn Forest.", "a zone uses the appropriate place phrase")
returnNote.encounters[1].zone = nil
Eq(Note(returnNote), "It slew me.", "a missing place leaves a direct death note")
local fightNote = { encounters = {
    { time = base, kind = "attempt", me = F.SELF.guid, zone = "Elwynn Forest" },
} }
Eq(Note(fightNote), "I fought it in Elwynn Forest.", "an ordinary fight names the opponent without claiming a victory")
fightNote.encounters[1].zone = nil
Eq(Note(fightNote), "I fought it.", "a fight note can identify the opponent without a place")
fightNote.encounters[1].visitID = "some-visit"
Eq(Note(fightNote), nil, "an instance-wide attempt does not prove personal participation")
local lootNote = { encounters = {
    { time = base, kind = "loot", me = F.SELF.guid, lootReceipts = {
        { link = "|cff0070dd|Hitem:209:0|h[Scout's Ring]|h|r", recipient = F.SELF.guid, count = 1 },
        { link = partyDrop.link, recipient = "Player-1-0000FACE", count = 1, quest = true },
    } },
} }
Eq(Note(lootNote), "I picked up Scout's Ring. A party member came away with Find 201.",
    "a notable find reads naturally under the creature's name and credits the party recipient separately")
local allyLoot = { kind = "loot", time = base, me = F.GARRICK.guid,
    loot = { { link = selfDrop.link } }, lootReceipts = { { link = selfDrop.link, count = 1 } } }
Eq(History.EncounterLoot(allyLoot)[1].label, "Recipient unknown", "a receipt without a readable recipient stays unknown")
allyLoot.lootReceipts[1].recipient = F.GARRICK.guid
Eq(History.LootDetails({ encounters = { allyLoot } })[1].label, "Your characters looted",
    "the aggregate makes its character scope explicit")

Section("Subject memories distinguish kinds of creatures, actual encounters and NPC services")
local function Memory(id, owner)
    if not History.Memory then return "" end
    return table.concat(History.Memory(owner or F.SELF.guid, { kind = "creature", id = id }), "\n")
end
local function Tooltip(unit)
    return table.concat(mock.UnitTooltip(unit.guid), "\n")
end

Section("Creature tooltips recall a scene worth keeping")
local trogg = Unit(60133, "2", "Stonebank Trogg", "normal", true)
local ownerGUID = F.SELF.guid
History.Record({ npcID = 60133, name = trogg.name[1], rank = "normal" }, {
    kind = "death", me = ownerGUID, time = base, zone = "Loch Modan", playerLevel = 12,
})
History.Record({ npcID = 60133, name = trogg.name[1], rank = "normal" }, {
    kind = "kill", me = ownerGUID, time = base + 60, zone = "Loch Modan", playerLevel = 12,
    partyKill = true, personal = true, source = trogg.guid,
})
Eq(Tooltip(trogg), "One slew me in Loch Modan.", "a same-day kill at the same level adds no comeback to the tooltip")
local troggStats = History.Statistics(ownerGUID, 60133)
Eq(troggStats.memory, "One slew me in Loch Modan.", "the creature portrait uses the same recollection")
local combatRows = {}
for _, row in ipairs(troggStats.sections[1].rows) do combatRows[row.key] = row.title end
Eq(combatRows["combat-personal"], "1 personal defeat", "the personal kill still counts in Statistics")
Eq(combatRows["combat-comeback"], nil, "Statistics reserves the comeback label for demonstrated progression")
Eq(#History.Get(60133).encounters, 2, "the death and the kill are still in the creature history")
local coyote = Unit(60110, "1", "Dustback Coyote", "normal", true)
local nextCoyote = Unit(60110, "2", "Dustback Coyote", "normal", true)
local fang = { link = "|cffffffff|Hitem:206:0|h[Dustback Fang]|h|r", sources = { nextCoyote.guid, 1 }, quest = true }
mock.now = base + ns.DAY
mock.SetUnit("target", coyote)
mock.fire("PARTY_KILL", F.SELF.guid, coyote.guid)
mock.now = base + 2 * ns.DAY
mock.SetUnit("target", nextCoyote)
mock.fire("PARTY_KILL", F.SELF.guid, nextCoyote.guid)
mock.loot = { fang }
mock.fire("LOOT_OPENED", false, false)
mock.fire("LOOT_SLOT_CLEARED", 1)
Receipt(LOOT_ITEM_SELF:format(fang.link), 1010, F.SELF.guid)
mock.fire("LOOT_CLOSED")
local coyoteProfile = Profile(60110)
Eq(#coyoteProfile.encounters, 2, "the two ordinary kills are recorded")
Eq(coyoteProfile.encounters[2].lootReceipts[1].recipient, F.SELF.guid, "the quest item was confirmed looted")
Eq(Tooltip(nextCoyote), "", "routine kills and a quest pickup with no recorded turning point leave the tooltip quiet")
Eq(History.EncounterLoot(coyoteProfile.encounters[2])[1].items[1].link, fang.link,
    "the exact quest loot is still available in the creature encounter")

local Hunts = ns.Hunts
local function Hunt(unit, questID, title, kills, rate, other, repeatedReceipt)
    local id = ns.NpcID(unit.guid)
    Hunts.Begin(route, { questID = questID, index = 1, title = title, item = "Dustback Fang", need = 3, itemID = 206 })
    local last
    for i = 1, kills do
        mock.now = mock.now + (repeatedReceipt and 1801 or 1)
        last = Unit(id, ("%x%03x"):format(questID, repeatedReceipt and 1 or i), unit.name[1], "normal", true)
        mock.SetUnit("target", last)
        mock.fire("PARTY_KILL", F.SELF.guid, last.guid)
    end
    local sources = { last.guid, 3 }
    if other then
        mock.SetUnit("mouseover", other)
        sources = { last.guid, 2, other.guid, 1 }
    end
    mock.loot = { { link = fang.link, sources = sources, quest = true } }
    mock.fire("LOOT_OPENED", false, false)
    Receipt(LOOT_ITEM_SELF_MULTIPLE:format(fang.link, 3), questID, F.SELF.guid)
    mock.fire("LOOT_CLOSED")
    return Hunts.Done(route, questID, 1, { t = mock.now, Rates = { function() return rate end } })
end

local lucky = Unit(60114, "1", "Moorfang Coyote", "normal", false)
local quick = Hunt(lucky, 81807, "A Gift for the Ferryman", 3, 25)
Check(quick and Hunts.GoodLuck(quick), "the journal can rate the apparent luck of the completed hunt")
Eq(Tooltip(lucky), "", "a short observed tally cannot establish how quickly the whole hunt went")

local slow = Hunt(nextCoyote, 81805, "A Fang for the Ferry", 34)
Check(slow and Hunts.BadLuck(route, slow), "the completed coyote hunt took unusually many kills")
local questStats = History.Statistics and History.Statistics(F.SELF.guid, 60110).quests or {}
Eq(#questStats, 1, "the completed hunt appears in the creature's quest statistics")
Eq(questStats[1].kills, 34, "the quest statistic counts distinct observed defeats")
Eq(questStats[1].need, 3, "the collected objective has its own target quantity")
Eq(questStats[1].title, "A Fang for the Ferry", "the quest statistic uses the actual quest's title")
Eq(Tooltip(nextCoyote), "After at least 34 kills, I finally had the Dustback Fangs for “A Fang for the Ferry”.",
    "a long hunt shows why the fangs were worth remembering")
mock.now = mock.now + ns.DAY
Hunt(nextCoyote, 81806, "Fangs for the Tannery", 4, 75)
questStats = History.Statistics(F.SELF.guid, 60110).quests
Eq(#questStats, 2, "the page statistics include the routine hunt beside the memorable hunt")
Eq(questStats[1].kills, 4, "the lead statistic belongs to the newest hunt")
Eq(Tooltip(nextCoyote), "After at least 34 kills, I finally had the Dustback Fangs for “A Fang for the Ferry”.",
    "a later routine hunt does not displace a remarkable one")

local mixed = Unit(60115, "1", "Briar Coyote", "normal", false)
local combined = Hunt(mixed, 81808, "Tooth and Claw", 33, nil, Unit(61000, "1", "Mire Lurker", "normal", true))
Check(combined and not combined.byKind, "the second creature supplied loot without a counted kill")
Eq(Tooltip(mixed), "", "a second dropper with no counted kills still rules out a single-creature hunt memory")
local duplicateLoot = Unit(60117, "2", "River Coyote", "normal", false)
local repeated = Hunt(duplicateLoot, 81809, "Teeth for the Ferry", 34, 25, nil, true)
Check(repeated and repeated.kills == 34 and Hunts.BadLuck(route, repeated),
    "a repeated receipt could inflate the hunt's raw tally")
Eq(Tooltip(duplicateLoot), "", "the same corpse cannot support a long hunt memory by repetition")
Eq(History.Statistics(F.SELF.guid, 60117).quests[1].kills, 1, "a repeated receipt follows one defeat into quest statistics")
Eq(#History.Statistics(F.GARRICK.guid, 60110).quests, 0, "quest statistics stay with the observing diarist")

local stag = Unit(60111, "1", "Mooncrest Stag", "normal", false)
local band = "|cff0070dd|Hitem:207:0|h[Moonstone Band]|h|r"
History.Record({ npcID = 60111, name = "Mooncrest Stag" }, { kind = "loot", time = base + ns.DAY,
    me = F.SELF.guid, subZone = "Redbank Ruins", lootReceipts = {
        { link = fang.link, recipient = F.SELF.guid, quest = true },
        { link = band, recipient = F.SELF.guid },
        { link = band, recipient = F.FRIEND.guid },
    },
})
History.Record({ npcID = 60111, name = "Mooncrest Stag" }, { kind = "loot", time = base + 2 * ns.DAY,
    me = F.SELF.guid, zone = "Mulgore", lootReceipts = { { link = fang.link, recipient = F.SELF.guid, quest = true } },
})
Eq(Tooltip(stag), "I came away with Moonstone Band at Redbank Ruins.",
    "a confirmed find keeps its own place and is not buried by a later quest pickup")
local batFind = Unit(60112, "1", "Marsh Bat", "normal", false)
History.Record({ npcID = 60112, name = "Marsh Bat" }, { kind = "loot", time = base,
    me = F.SELF.guid, zone = "Mulgore", lootReceipts = { { link = band, recipient = F.FRIEND.guid } },
})
Eq(Tooltip(batFind), companion .. " came away with Moonstone Band.",
    "a companion gets credit for their own find without borrowing my location")

local rare = Unit(60113, "2", "Ashmane", "rare", false)
History.Record({ npcID = 60113, name = "Ashmane", rank = "rare" }, { kind = "kill", time = base,
    me = F.SELF.guid, personal = true, subZone = "Redbank Ruins",
    source = Unit(60113, "1", "Ashmane", "rare", true).guid,
})
mock.SetUnit("target", rare)
mock.fire("PLAYER_TARGET_CHANGED")
mock.RunTooltipPreparation()
Eq(table.concat(mock.DrawUnitTooltip(rare.guid), "\n"), "I brought one down at Redbank Ruins.",
    "a different spawn draws the already prepared memory of a personal rare victory")
Eq(Memory(60113, F.GARRICK.guid), "", "the other diarist cannot inherit the rare victory")

Section("Well-sampled personal loot can supply the one tooltip fact")
local weaver = { npcID = 60119, name = "Moor Weaver" }
local livingWeaver = Unit(60119, "30", weaver.name, "normal", false)
local cloth = "|cffffffff|Hitem:4306:0|h[Silk Cloth]|h|r"
for i = 1, 19 do
    History.Record(weaver, { kind = "kill", time = base + i, me = F.SELF.guid, personal = true,
        source = Unit(60119, tostring(i), weaver.name, "normal", true).guid,
        personalLootSample = i <= 5 and { { link = cloth, count = 2 } } or {} })
end
Eq(Tooltip(livingWeaver), "", "a smaller sample stays on the page")
History.Record(weaver, { kind = "kill", time = base + 20, me = F.SELF.guid, personal = true,
    source = Unit(60119, "20", weaver.name, "normal", true).guid, personalLootSample = {} })
Eq(Tooltip(livingWeaver), "I found Silk Cloth on 5 of 20 corpses I looted alone.",
    "the tooltip uses corpse frequency rather than number of pieces")
History.Record(weaver, { kind = "loot", time = base + 21, me = F.SELF.guid,
    lootReceipts = { { link = band, recipient = F.SELF.guid, count = 1 } }, zone = "Mulgore" })
Eq(Tooltip(livingWeaver), "I came away with Moonstone Band in Mulgore.",
    "the specific find wins one line over the independent material rate")

Section("Subject memories distinguish kinds of creatures, actual encounters and NPC services")
local recurring = { npcID = 60101, name = "Moor Wolf" }
for i = 1, 2 do
    History.Record(recurring, { kind = "kill", personal = true, time = base + i * ns.DAY, me = F.SELF.guid,
        source = Unit(recurring.npcID, tostring(i), recurring.name, "normal", true).guid, zone = "Redbank Ruins" })
end
Eq(Memory(recurring.npcID), "", "different dates alone leave ordinary fights in the encounter history")
local oldKey = "encounter:410:22"
History.Record({ key = oldKey, name = "Moor Wolf" }, {
    kind = "attempt", time = base + ns.DAY, me = F.SELF.guid, encounter = "431:1", visitID = 431,
})
History.Record({ key = oldKey, npcID = recurring.npcID, name = "Moor Wolf" }, {
    kind = "kill", time = base + ns.DAY, me = F.SELF.guid, encounter = "431:1", visitID = 431,
})
Eq(Memory(oldKey), "", "a linked encounter cannot borrow the type's personal outdoor victories")
Eq(Memory(recurring.npcID), "", "a linked group outcome does not become a personal victory")
local duplicate = { npcID = 60109, name = "Marsh Rat" }
for i = 1, 2 do
    History.Record(duplicate, { kind = "kill", personal = true, time = base + i * ns.DAY, me = F.SELF.guid,
        source = Unit(duplicate.npcID, "1", duplicate.name, "normal", true).guid, zone = "Mulgore" })
end
Eq(Memory(duplicate.npcID), "", "repeated receipts for the same ordinary defeat add no scene")
History.Record({ npcID = 60102, name = recurring.name }, {
    kind = "loot", time = base + ns.DAY, me = F.SELF.guid, loot = { { link = selfDrop.link, count = 1 } },
})
Eq(Memory(60102), "", "a creature with the same name and uncredited loot inherits no fight")

local trader = Unit(60103, "1", "Moor Trader", "normal", false)
mock.SetUnit("npc", trader)
mock.now = base + ns.DAY
mock.fire("MERCHANT_SHOW")
mock.fire("MERCHANT_SHOW")
Eq(Memory(60103), "", "a merchant window alone does not establish a milestone")
mock.fire("MERCHANT_CLOSED")
mock.now = base + 2 * ns.DAY
mock.fire("MERCHANT_SHOW")
mock.fire("MERCHANT_CLOSED")
Eq(Memory(60103), "", "routine visits remain quiet even when repeated")
mock.SetUnit("npc", nil)
mock.SetUnit("target", Unit(60104, "1", "Another Trader", "normal", false))
mock.fire("MERCHANT_SHOW")
Eq(Memory(60104), "", "a selected creature is not evidence that it provided a service")
local giver = { npcID = 60105, name = "Moor Warden" }
ns.ChapterEvidence.Append(route, { kind = "dialogue", npcID = giver.npcID, giver = giver.name,
    questID = 81801, title = "Lanterns on the Moor", t = base + ns.DAY }, {})
Eq(Memory(giver.npcID), "", "a quest offer alone is not a recorded deed with its giver")
local turnIn = ns.Quests.TurnIn(route, 81801, base + ns.DAY + 120, "Lanterns on the Moor", 120, 10,
    { id = giver.npcID, name = giver.name })
Check(turnIn and turnIn.handInNpcID == giver.npcID, "the NPC is linked to the exact hand-in")
Eq(Tooltip(Unit(giver.npcID, "2", giver.name, "normal", false)), "I turned in “Lanterns on the Moor” to them.",
    "the actual hand-in earns the one NPC recollection")
mock.SetUnit("npc", Unit(60107, "1", "Moor Trainer", "normal", false))
mock.fire("TRAINER_SHOW")
Eq(Memory(60107), "", "a training visit without a confirmed skill stays out of the tooltip")
local trainer = Unit(60107, "2", "Moor Trainer", "normal", false)
mock.SetUnit("nameplate17", trainer)
mock.fire("NAME_PLATE_UNIT_ADDED", "nameplate17")
mock.RunTooltipPreparation()
Eq(table.concat(mock.DrawUnitTooltip(trainer.guid), "\n"), "", "the prewarmed tooltip also leaves an ordinary visit quiet")
Eq(table.concat(mock.UnitTooltip(trader.guid), "\n"), "", "the ordinary unit tooltip leaves routine commerce quiet")

Section("The Creatures page reveals the captured statistics through its normal controls")
ns.UI.ShowJournal(nil, "creatures")
local creatures = ns.UI.Journal.Creatures
local page = creatures.Page()
local function StatsReading()
    local lines = {}
    for i, line in ipairs(page.history.data) do
        page.history:Reveal(i)
        local row = page.history:RowOf(i)
        if line.statTitle then lines[#lines + 1] = row.statTitle:GetText() end
        if line.statDetail then lines[#lines + 1] = row.statDetail:GetText() end
    end
    return table.concat(lines, "\n")
end
creatures.Select(weaver.npcID)
Check(page.showingStats, "the loot rates are visible when selecting the creature")
Eq(page.note:GetText(), Memory(weaver.npcID), "the captured loot-rate memory leads the selected profile")
local reading = StatsReading()
Check(reading:find("Silk Cloth", 1, true) and reading:find("5 of 20", 1, true) and reading:find("0.50 per corpse", 1, true),
    "the real loot sample renders with its frequency, quantity and average")
creatures.Select(ns.NpcID(nextCoyote.guid))
Check(page.showingStats, "the quest kill counts are visible when selecting the creature")
Eq(page.note:GetText(), Tooltip(nextCoyote), "the standout hunt leads the selected creature as it does the tooltip")
reading = StatsReading()
Check(reading:find("34 recorded kills", 1, true) and reading:find("4 recorded kills", 1, true),
    "the page displays both the memorable hunt and the later ordinary one")
creatures.Select(giver.npcID)
Check(page.showingStats, "a quest recipient with no combat history opens straight to milestones")
Check(StatsReading():find("Lanterns on the Moor", 1, true), "the actual confirmed hand-in is shown on the NPC’s page")
ns.UI.CloseJournal()

Section("An available archive contributes an older encounter to the same owner's memory")
local archiveAddon = "AdventurersDiary_Archive"
local previousLoaded = C_AddOns.IsAddOnLoaded
C_AddOns.IsAddOnLoaded = function(name) return name == archiveAddon or previousLoaded(name) end
local archiveGlobal = ns.diaryShared and "AdventurersDiaryArchiveDB" or "AdventurersDiaryArchiveCharDB"
local previousArchive = _G[archiveGlobal]
local owner = F.SELF.guid
local oldDialogue = ns.ChapterEvidence.Append(route, { kind = "dialogue", npcID = 60108, giver = "Old Warden",
    questID = 81801, title = "The Old Lantern", t = base - 45 * ns.DAY }, {})
local oldPet = Unit(60116, "1", "Ambercrest Raptor", "normal", false)
local oldTame = ns.Hunter.Tamed(route, { t = base - 47 * ns.DAY, npcID = 60116,
    beast = oldPet.name[1], name = "Thistle", family = "Raptor" }, { mapID = 1412, x = 0.4, y = 0.5 })
local moth = { npcID = 60106, name = "Lantern Moth" }
local old = History.Record(moth, { kind = "death", time = base - 45 * ns.DAY, me = owner, zone = "Mulgore" })
History.Record(moth, { kind = "kill", personal = true, time = old.time + ns.DAY, me = owner, zone = "Mulgore" })
History.Record(moth, { kind = "kill", personal = true, time = base + ns.DAY, me = owner, zone = "Mulgore" })
local reference = ns.History.Ref(old)
local journal, seq = ns.HistoryRevisions.Snapshot(owner, ns.HistoryRevisions.Current(owner))
local state, first, _, version = ns.HistoryRevisions.IntervalAt(journal, reference, seq)
local digest = ns.HistoryArchive.Signature(state.record)
local copies = { [digest] = state.record }
_G[archiveGlobal] = { format = 1, owners = { [owner] = { [journal.epoch] = { [reference] = { [first] = copies } } } } }
version.archive, state.record = digest, {}
table.remove(History.Get(moth.npcID).encounters, 1)
local function Archive(record, list)
    local ref = ns.History.Ref(record)
    local saved, since, _, revision = ns.HistoryRevisions.IntervalAt(journal, ref, seq)
    local signature = ns.HistoryArchive.Signature(saved.record)
    _G[archiveGlobal].owners[owner][journal.epoch][ref] = { [since] = { [signature] = saved.record } }
    revision.archive, saved.record = signature, {}
    for i, entry in ipairs(list) do
        if entry == record then table.remove(list, i); break end
    end
    return ref
end
Archive(oldDialogue, route.chapterEvidence)
local tameRef = Archive(oldTame, route.tames)
local huntRef = Archive(slow, route.hunts)
Eq(Tooltip(Unit(moth.npcID, "1", moth.name, "normal", false)),
    "One slew me in Mulgore.", "an archived death is recalled without turning subsequent routine kills into a comeback")
Eq(Memory(60108), "", "an archived offer still lacks an NPC milestone")
Eq(Tooltip(oldPet), "I tamed one of these in Mulgore. I called it Thistle.",
    "an archived tame can recall a companion with the last retained name")
Eq(History.Statistics(owner, oldTame.npcID).memory, Tooltip(oldPet),
    "the archived tame leads the creature profile with the same memory")
ns.UI.ShowJournal(nil, "creatures")
local pages = ns.UI.Journal.Creatures
pages.Select(oldTame.npcID)
Eq(pages.Page().selected, oldTame.npcID, "a creature known only through an archived tame can be selected in the index")
Eq(pages.Page().note:GetText(), Tooltip(oldPet), "the tame-only profile visibly tells the same story")
ns.History.EraseRevision(owner, tameRef)
Eq(Tooltip(oldPet), "", "an erased archived tame leaves no memory")
Eq(History.Statistics(owner, oldTame.npcID).memory, nil, "the erased tame disappears from the profile too")
ns.Fire("SD_DIARY_VIEW_INVALIDATED", owner)
Check(pages.Page().selected ~= oldTame.npcID, "erasing the only evidence removes the tame-only profile")
ns.UI.CloseJournal()
Eq(Tooltip(nextCoyote), "After at least 34 kills, I finally had the Dustback Fangs for “A Fang for the Ferry”.",
    "an archived hunt keeps its corroborated creature connection and quest title")
ns.History.EraseRevision(owner, huntRef)
Eq(Tooltip(nextCoyote), "I brought down 40 of these, more than any other creature in my diary.",
    "an erased archived hunt yields to the independent recorded combat milestone")
copies[digest] = nil
local partial, complete = History.Memory(owner, { kind = "creature", id = moth.npcID })
Eq(complete, false, "an unavailable record leaves a partial reading")
Eq(table.concat(partial, "\n"), "", "an unavailable setback cannot turn ordinary wins into a comeback")
ns.History.EraseRevision(owner, reference)
Eq(Memory(moth.npcID), "", "an erased archived setback cannot supply a comeback")
_G[archiveGlobal] = previousArchive
C_AddOns.IsAddOnLoaded = previousLoaded

Section("The archive survives database reload and follows delete-all")
ns.SaveDB()
ns.InitDB()
Eq(#Profile(991).encounters, 6, "the full observed history is saved")
local savedReceipts = Profile(2100).encounters[2].lootReceipts
Eq(savedReceipts and savedReceipts[2].recipient, F.FRIEND.guid, "confirmed attribution survives reload")
ns.Characters.Forget(F.FRIEND.guid)
Eq(#Profile(2100).encounters[2].lootReceipts, 2, "forgetting a party member removes their identifying receipts")
ns.Characters.Forget(F.GARRICK.guid)
Eq(#Profile(2020).encounters, 1, "forgetting an observer removes their creature sightings only")
Eq(ns.History.Resolve(ns.ownGUID, ownerRef).record, Profile(2020).encounters[1],
    "the remaining observer still resolves to its exact sighting")
ns.WipeData()
Eq(#History.List(), 0, "delete-all clears the creature history")
