-- Encounters start and end at the same client boundaries as the feature
-- that supplies the fight map. Allocate an identity only if something
-- attributable needs it. Delayed producers keep the original fight object.
local _, ns = ...
local Stories, Journey = ns.CombatStories, ns.Journey
local Meter = Stories.Meter
local active, last, openingCasts
local road, seen, partyRoad = {}, {}, {}
local aftermath = setmetatable({}, { __mode = "k" })
local DEATH_GRACE = 2
local LINGER = 12
local RETURN_WINDOW, REACH, LEAVE = 120, 18, 35
local POINTS = { "target", "focus", "mouseover" }
local NO_PARTY = {}
local OPENING_CASTS = 3
local MAX_CASTS, MAX_CASTERS, MAX_SPELLS = 2048, 12, 64
local VISIBLE = { visible = true }

local function Clock()
    return GetTime and GetTime() or ns.Now()
end

local function Live()
    return not ns.dbReadOnly and Journey.Kept() or nil
end

local function Place(where)
    return where.instanceID and "instance:" .. where.instanceID
        or where.mapID and (ns.ZoneOf(where.mapID) or where.mapID)
end

function Stories.Current()
    if active and active.journey == Live() then
        local here = Place(ns.Where())
        if here and active.place == here then return active end
    end
end

-- A quest read queued during combat can settle just after combat ends.
function Stories.RecentlyClosed(fight)
    return fight and fight == last and not active and fight.journey == Live()
        and fight.place == Place(ns.Where()) and Clock() - fight.closedAt <= 1
end

function Stories.Reference(fight)
    if not fight or fight.journey ~= Live() or fight.discarded then return end
    if not fight.saved then fight.saved = Stories.Store(fight) end
    return fight.saved.diaryRecordID
end

function Stories.DeathEncounterID()
    local fight = Stories.Current()
    if not fight and last and last.result == "unknown" and last.journey == Live()
        and Clock() - last.closedAt <= DEATH_GRACE and last.place == Place(ns.Where()) then
        fight = last
    end
    return Stories.Reference(fight)
end

local function New(j, where)
    return { journey = j, where = where, place = Place(where), started = ns.Now(), forgotten = {}, kills = {} }
end

local function Close(fight, at, outcome)
    fight.ended, fight.closedAt, fight.result = at, Clock(), outcome
    if fight.saved then
        Stories.Finish(fight)
    elseif fight.spellUses then
        Stories.Reference(fight)
    end
    Meter.Finish(fight, function(totals)
        if fight.journey ~= Live() or fight.discarded then return end
        fight.combatTotals = totals
        if fight.saved then Stories.Finish(fight)
        else Stories.Reference(fight) end
    end)
    fight.spellUses, fight.castLog = nil, nil
    if active == fight then
        active, last = nil, fight
    elseif last == nil or last == fight then
        last = fight
    end
end

ns.On("PLAYER_REGEN_ENABLED", function()
    openingCasts = nil
    local fight = Stories.Current()
    if fight then
        local alive = ns.Plain(UnitIsDeadOrGhost("player")) == false
        Close(fight, ns.Now(), alive and "left" or "unknown")
    elseif active then
        active.discarded, active = true, nil
        Meter.Reset()
    end
end)

ns.On("SD_YOU_DIED", function(_, death)
    local fight = Stories.Current() or last
    local history = death.record
    if fight and history and fight.journey == Live() and fight.place == Place(death.where) then
        if history.encounterID and fight.saved and history.encounterID == fight.saved.diaryRecordID then
            Close(fight, death.time, "died")
        end
        if next(fight.kills) and (not fight.ended or death.time - fight.ended <= LINGER) then
            aftermath[death] = fight
        end
    elseif active then
        active.discarded, active = true, nil
        Meter.Reset()
    end
end)

ns.On("PLAYER_DEAD", function()
    if not ns.InBattleground() or ns.Feigning("player") then return end
    local fight, at = Stories.Current() or last, ns.Now()
    ns.After(0, function()
        if fight and not fight.discarded and fight.journey == Live()
            and (fight == active or (fight == last and fight.result == "unknown" and at - fight.ended <= DEATH_GRACE)) then
            Close(fight, at, "died")
        end
    end)
end)

ns.On("PARTY_KILL", function(_, actor, victim)
    local fight = Stories.Current()
    victim, actor = ns.Plain(victim), ns.SafeGUID(actor)
    local npc = ns.NpcID(victim)
    if not fight or not actor or (actor ~= ns.ownGUID and not ns.Roster.Has(actor)) or not npc
        or fight.kills[victim] then return end
    if (fight.killCount or 0) >= 32 then fight.killsCapped = true; return end
    fight.killCount = (fight.killCount or 0) + 1
    local own = actor == ns.ownGUID
    local unit = ns.CreatureNames.UnitForGUID(victim)
    local name = unit and ns.Plain(UnitName(unit)) or ns.CreatureNames.Of(fight.journey, npc)
    if name == UNKNOWNOBJECT or name == UNKNOWN then name = nil end
    local partyActor = not own and ns.Group.VisibleParty()[actor] and actor or nil
    fight.kills[victim] = { at = ns.Now(), npc = npc, name = ns.Diary.Clean(name, 120), order = fight.killCount, own = own,
        party = partyActor ~= nil, partyActor = partyActor and not fight.forgotten[actor] and actor or nil }
end)

-- Compare event order within one live fight. Several callbacks and a quest
-- read can use the same second, so wall-clock timestamps alone cannot join them.
function Stories.QuestKills(fight, first, target, count)
    if fight.killsCapped then return end
    local byName = type(target) == "function"
    local own, party, npc, name = 0, 0
    local contributors = {}
    for _, kill in pairs(fight.kills) do
        if kill.order > first then
            if byName and not kill.name then return end
            local matches = byName and target(kill.name) or kill.npc == target
            if matches then
                if npc and (npc ~= kill.npc or byName and name ~= kill.name) then return end
                npc, name = kill.npc, kill.name
                if kill.own then own = own + 1
                elseif kill.party then
                    party = party + 1
                    if kill.partyActor then
                        contributors[kill.partyActor] = math.max(contributors[kill.partyActor] or 0, kill.at)
                    end
                else return end
            end
        end
    end
    if own + party == count then return own, party, npc, name, contributors end
end

ns.On("SD_DEATH_RECAP", function(_, death, killer)
    local fight, record = aftermath[death], death.record
    aftermath[death] = nil
    if not fight or not record or not killer.periodic or type(killer.fatalAt) ~= "number" then return end
    local kill = fight.kills[killer.sourceGUID]
    local killed = kill and kill.at
    if not killed or killed + 1 > killer.fatalAt or death.time - killed > LINGER
        or (record.encounterID and record.encounterID ~= Stories.Reference(fight)) then return end
    local id = Stories.Reference(fight)
    if not id then return end
    Close(fight, death.time, "died")
    record.encounterID, record.periodicAfterKill = id, true
    Journey.Touch()
end)

local function Near(x, y, point, radius)
    return (x - point.x)^2 + (y - point.y)^2 <= radius^2
end

local function Point(token)
    if not UnitPosition or not UnitIsVisible or ns.Plain(UnitIsVisible(token)) ~= true
        or ns.Plain(UnitCanAttack("player", token)) ~= false then return end
    local guid = ns.SafeGUID(UnitGUID(token))
    if not guid or guid == ns.ownGUID then return end
    local y, x, _, world = UnitPosition(token)
    x, y, world = ns.Plain(x), ns.Plain(y), ns.Plain(world)
    if type(x) == "number" and type(y) == "number" and type(world) == "number" then
        return guid, x, y, world
    end
end

local function Party()
    if IsInGroup and ns.Plain(IsInGroup()) == true and IsInRaid and ns.Plain(IsInRaid()) == false then
        return ns.Units.Group()
    end
    return NO_PARTY
end

local function PartyAllowed(guid)
    return not ns.AutoAdd.Declined(guid) and not (C_FriendList and C_FriendList.IsIgnoredByGuid
        and ns.Plain(C_FriendList.IsIgnoredByGuid(guid)) == true)
end

local function CastActor(unit, fight)
    if unit == "player" then return "player" end
    if not unit:match("^party[1-4]$") or not IsInGroup or ns.Plain(IsInGroup()) ~= true
        or not IsInRaid or ns.Plain(IsInRaid()) ~= false or not UnitIsVisible
        or not UnitAffectingCombat or ns.Plain(UnitAffectingCombat(unit)) ~= true then return end
    local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
    if guid and not fight.forgotten[guid] and PartyAllowed(guid) then return guid end
end

local function CountCast(fight, actor, unit, cast, spell)
    -- Keep cast GUIDs in memory only. A successful cast counts once, even
    -- when it hits more than one enemy or the same event arrives twice.
    local log = fight.castLog or { seen = {}, spells = {}, count = 0, actors = 0 }
    if log.seen[cast] then return end
    local uses = fight.spellUses or {}
    local entry = uses[actor]
    if log.count >= MAX_CASTS or (not entry and log.actors >= MAX_CASTERS)
        or (entry and not entry.counts[spell] and log.spells[actor] >= MAX_SPELLS) then
        fight.spellUsesCapped = true
        return
    end
    if not entry then
        if actor ~= "player" and not ns.Characters.FullName(actor) and not ns.Characters.ObserveUnit(unit) then return end
        entry = { counts = {}, opening = {} }
        uses[actor], log.spells[actor], log.actors = entry, 0, log.actors + 1
    end
    if not entry.counts[spell] then log.spells[actor] = log.spells[actor] + 1 end
    entry.counts[spell] = (entry.counts[spell] or 0) + 1
    if #entry.opening < OPENING_CASTS then entry.opening[#entry.opening + 1] = spell end
    log.seen[cast], log.count = true, log.count + 1
    fight.spellUses, fight.castLog = uses, log
end

local function AutoAttack(spell)
    if not C_Spell then return false end
    return (C_Spell.IsAutoAttackSpell and ns.Plain(C_Spell.IsAutoAttackSpell(spell)) == true)
        or (C_Spell.IsRangedAutoAttackSpell and ns.Plain(C_Spell.IsRangedAutoAttackSpell(spell)) == true)
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, cast, spell)
    unit, cast, spell = ns.Plain(unit), ns.Plain(cast), ns.Plain(spell)
    if type(unit) ~= "string" or type(cast) ~= "string" or cast == "" or #cast > 128
        or type(spell) ~= "number" or not (spell > 0 and spell <= 2147483647 and spell % 1 == 0) then return end
    if active then
        local actor = CastActor(unit, active)
        local fight = actor and Stories.Current()
        if fight and not AutoAttack(spell) then CountCast(fight, actor, unit, cast, spell) end
    elseif unit == "player" and UnitAffectingCombat and ns.Plain(UnitAffectingCombat("player")) == true
        and Live() and not AutoAttack(spell) then
        -- A cast can arrive just before the combat notification. Buffer it
        -- only while the client already shows combat, through this frame.
        local pending = openingCasts
        if not pending then
            pending = { journey = Live(), place = Place(ns.Where()), seen = {} }
            openingCasts = pending
            ns.After(0, function() if openingCasts == pending then openingCasts = nil end end)
        end
        if #pending < OPENING_CASTS and not pending.seen[cast] then
            pending[#pending + 1], pending.seen[cast] = { cast = cast, spell = spell }, true
        end
    end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    local pending = openingCasts
    openingCasts = nil
    local journey = Live()
    if active or not journey or ns.Duelling() or ns.Feigning("player")
        or ns.Plain(UnitIsDeadOrGhost("player")) ~= false then return end
    active, last = New(journey, ns.Where()), nil
    local where = active.where
    if where.instanceType == "pvp" then
        local match = ns.Matches.Current()
        if match and match.me == ns.ownGUID then active.matchID = match.id end
    elseif where.instanceType == "party" or where.instanceType == "raid" then
        local inside, visit = ns.Instances.Inside()
        if inside and visit.instanceID == where.instanceID then active.visitID = visit.id end
    end
    Meter.Start(active)
    if pending and pending.journey == journey and active.place and pending.place == active.place then
        for _, cast in ipairs(pending) do CountCast(active, "player", "player", cast.cast, cast.spell) end
    end
end)

local function SampleParty(sample)
    local units = Party()
    if units == NO_PARTY then
        if next(partyRoad) then partyRoad = {} end
        return
    end
    local current = {}
    for _, unit in ipairs(units) do
        local guid, x, y, world = Point(unit)
        if guid and world == sample.inst and PartyAllowed(guid) then
            local last = partyRoad[guid]
            if last and (last.world ~= world or last.mapID ~= sample.mapID or sample.t - last.at > RETURN_WINDOW) then
                last = nil
            end
            local close = Near(sample.wx, sample.wy, { x = x, y = y }, REACH)
            if close then
                local returned = last and last.returned
                if last and last.awayAt and sample.t > last.awayAt
                    and Near(x, y, last, REACH) and Near(sample.wx, sample.wy, last, REACH) then
                    returned = { t = sample.t, x = x, y = y, subZone = sample.subZone,
                        firstAt = last.at, awayAt = last.awayAt }
                end
                if returned and sample.t - returned.t > 15 then returned = nil end
                current[guid] = { at = sample.t, x = x, y = y, world = world, mapID = sample.mapID,
                    returned = returned }
            elseif last then
                -- A visible companion still at the original place establishes
                -- separation. An unreadable party token cannot do so.
                if sample.t > last.at and Near(x, y, last, REACH)
                    and not Near(sample.wx, sample.wy, last, LEAVE)
                    and not Near(sample.wx, sample.wy, { x = x, y = y }, LEAVE) then
                    last.awayAt, last.returned = last.awayAt or sample.t, nil
                end
                current[guid] = last
            end
        end
    end
    partyRoad = current
end

-- A return needs three readings: beside this person, away from them,
-- beside the same person at the original place. Coordinates are transient.
ns.On("SD_ROAD_SAMPLE", function(_, journey, sample, replayed)
    if type(sample.wx) ~= "number" or type(sample.wy) ~= "number" then return end
    if replayed then
        partyRoad = {}
    elseif journey == Live() then
        SampleParty(sample)
    end
    for guid, point in pairs(road) do
        if point.world ~= sample.inst or sample.t - point.at > RETURN_WINDOW then
            road[guid] = nil
        elseif not Near(sample.wx, sample.wy, point, LEAVE) then
            point.left = true
        end
    end
    for _, token in ipairs(POINTS) do
        local guid, x, y, world = Point(token)
        if guid and world == sample.inst and Near(sample.wx, sample.wy, { x = x, y = y }, REACH) then
            local point = road[guid]
            if point and point.left and Near(x, y, point, REACH)
                and Near(sample.wx, sample.wy, point, REACH) then
                seen[guid] = { at = sample.t, x = x, y = y, world = world }
            end
            road[guid] = { at = sample.t, x = x, y = y, world = world }
        end
    end
    for guid, point in pairs(seen) do
        if point.world ~= sample.inst or sample.t - point.at > 15 then seen[guid] = nil end
    end
end)

ns.On("SD_OWN_QUEST_HAND_IN_RECORDED", function(_, journey, quest)
    if journey ~= Live() or not quest.mapID or not next(partyRoad) then return end
    local x, y, world = ns.WorldWhere()
    if type(x) ~= "number" or type(y) ~= "number" then return end
    for _, unit in ipairs(Party()) do
        local guid, px, py, partyWorld = Point(unit)
        local state = guid and partyRoad[guid]
        local result = state and state.returned
        if result and quest.t > result.t and quest.t - result.t <= 15 and state.mapID == quest.mapID
            and state.world == world and partyWorld == world and Near(x, y, result, REACH)
            and Near(x, y, { x = px, y = py }, REACH) and PartyAllowed(guid) and ns.Characters.ObserveUnit(unit) then
            state.returned = nil
            ns.ChapterEvidence.Append(journey, { kind = "questRegroup", guid = guid, me = ns.ownGUID,
                t = quest.t, questID = quest.questID, cycle = quest.cycle,
                firstAt = result.firstAt, awayAt = result.awayAt, returnedAt = result.t },
                { mapID = quest.mapID, subZone = result.subZone })
        end
    end
end)

local function Returned(guid, at)
    local point = seen[guid]
    if not point or at < point.at or at - point.at > 15 then return end
    local x, y, world = ns.WorldWhere()
    if world == point.world and type(x) == "number" and type(y) == "number" and Near(x, y, point, REACH) then
        seen[guid] = nil
        return true
    end
end

-- Nil actor or recipient denotes the diary owner. Never retain the owner's
-- GUID again inside its own saved record.
function Stories.Aid(fight, facts)
    if not fight or fight.journey ~= Live() or fight.discarded then return end
    local kept = {}
    for _, fact in ipairs(facts) do
        if not ((fact.actor and fight.forgotten[fact.actor]) or (fact.recipient and fight.forgotten[fact.recipient])) then
            if not fact.actor and fact.recipient and not fact.returned then
                fact.returned = Returned(fact.recipient, fact.at or fight.started)
            end
            kept[#kept + 1] = fact
        end
    end
    local id = #kept > 0 and Stories.Reference(fight)
    if not id then return end
    Stories.AddAid(fight.saved, kept)
    for _, fact in ipairs(kept) do
        if not fact.actor and fact.recipient and (fact.returned or fact.recipientFell or fact.substantial
            or (not fact.grouped and fact.action == "kill") or fight.result == "died") then
            ns.Interactions.Add(fact.recipient, "combat_aid_given", { time = fact.at or fight.ended or ns.Now(),
                where = fight.where, session = false, context = {
                    encounter = id, action = fact.action, name = fact.name, rank = fact.rank,
                    returned = fact.returned, spellID = fact.spellID, grouped = fact.grouped, recipientFell = fact.recipientFell,
                    substantial = fact.substantial,
                } })
        end
    end
end

function Stories.Bandage(record)
    local j, guid = Live(), record.patient
    if not (j and guid) then return end
    local fight = Stories.Current()
    record.returnedToPatient = Returned(guid, record.t)
    if not fight and record.returnedToPatient then
        fight = New(j, ns.Where())
        fight.ended = record.t
    end
    record.encounter = Stories.Reference(fight)
end

ns.On("SD_ROAD_PAUSE", function(_, reason)
    partyRoad = {}
    if reason ~= "in combat" then road, seen = {}, {} end
end)

ns.On("SD_GROUP_LEFT", function(_, guid) partyRoad[guid] = nil end)
ns.On("GROUP_ROSTER_UPDATE", function()
    if not next(partyRoad) then return end
    local current = {}
    for _, unit in ipairs(Party()) do
        local guid = ns.PlayerGUIDFromUnit(unit)
        if guid then current[guid] = partyRoad[guid] end
    end
    partyRoad = current
end)

local function Clear()
    if active then active.discarded = true end
    if last then last.discarded = true end
    active, last, openingCasts, road, seen, partyRoad = nil, nil, nil, {}, {}, {}
    aftermath = setmetatable({}, { __mode = "k" })
    Meter.Reset()
end

ns.On("PLAYER_LEAVING_WORLD", Clear)
ns.On("PLAYER_ENTERING_WORLD", Clear)
ns.On("SD_DUEL_STARTED", Clear)
ns.On("SD_DIARY_CHANGED", Clear)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Clear() end
end)

local function ForgetActor(fight, guid)
    if not fight then return end
    fight.forgotten[guid] = true
    for _, kill in pairs(fight.kills) do
        if kill.partyActor == guid then kill.partyActor = nil end
    end
end

ns.RegisterStore("combat evidence in progress", function(guid)
    if not guid then Clear(); return end
    road[guid], seen[guid], partyRoad[guid] = nil, nil, nil
    ForgetActor(active, guid)
    ForgetActor(last, guid)
    if active and active.spellUses then
        active.spellUses[guid] = nil
        if not next(active.spellUses) then active.spellUses = nil end
    end
end)
