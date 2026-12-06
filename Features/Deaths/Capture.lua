-- Deaths capture (Kind.lua): deaths in a together session or a dungeon run,
-- and what killed them (SES-4, INS-30); and the user's own, on their route.
--
-- PLAYER_DEAD and UNIT_DIED say who died and nothing more: the combat log
-- that used to say who did it is closed to addons since 12.0. Two sources
-- are left, so a death is recorded with the first and improved by the second:
--
--   at the moment  The victim's target, when it is something that can attack
--                  them. Usually the killer, never certain: it shows as
--                  "probably".
--   after combat   The client's own death recap (C_DeathRecap). Readable once
--                  combat is over (probe, 8 Oct): the killing blow's source
--                  GUID and name, the spell, and everyone who hit in the last
--                  moments. The user's own death is the latest recap; a group
--                  member's needs the recap ID the damage meter lists for
--                  them, if it lists them at all (untested).
--
-- A recap is only used when its killing blow landed on the victim within a
-- few seconds of the recorded death, so a stale or unrelated one never is.
-- Whatever cannot be read leaves the guess, or no killer, in place.
--
-- The user's own death is told as SD_YOU_DIED at the moment, with the
-- guess, and SD_DEATH_RECAP when the recap arrives (Core/Events.lua's
-- header). Only a confirmed fatal hit from another player is a PvP death.
--
-- And every death of the user's goes on their route (Kind.lua's list),
-- with the creature or the world that did it and the creature's display,
-- read off a model frame, for the diary to draw it later. A session's
-- deaths are the session's (Sessions.Death, SetKiller: core).
--
-- This file loads before Capture/ now (features come first), so its
-- handlers run before any there on the same event: Capture/Journey.lua
-- (PLAYER_DEAD, PLAYER_REGEN_ENABLED), Features/CloseCalls/Capture.lua
-- (after this folder in the TOC; the judge was in Capture/Combat.lua,
-- since the hunts' alone, Features/Hunts/Capture.lua) and
-- Features/Witnesses/Capture.lua (listed after Capture/ in the TOC, where
-- its file was) all registered after it before as well, and
-- Capture/Menus.lua, Group.lua and Together.lua, which came before it,
-- listen to none of PLAYER_DEAD, UNIT_DIED or PLAYER_REGEN_ENABLED; the UI's
-- PLAYER_REGEN_ENABLED handlers (UI/Settings/Macro.lua,
-- UI/Windows/Reunion/Queue.lua, UI/Windows/Intro/Parcel.lua) still run
-- before it. So the order is what it was.
--
-- Features/CloseCalls/Capture.lua and Features/Hunts/Capture.lua (the
-- hunts, listed after Capture/) reach LookUp (below) at call time for a close call's or a hunt's
-- creature's display, guarded by `ns.Deaths`.

local addonName, ns = ...

local Deaths = ns.Deaths

-- How far the killing blow may be from the death as recorded.
local RECAP_SLACK = 10

-- After a death: a try every few seconds once combat is over, a limited
-- number of them, and none past the deadline however long the fight runs.
local RETRY_SECONDS = 3
local MAX_TRIES = 10
local DEADLINE = 10 * 60

--------------------------------------------------------------------------
-- The guess at the moment of death
--------------------------------------------------------------------------

-- Who a GUID is, as a killer: a player (kept by GUID) or a creature (by NPC
-- id). Neither for anything else.
local function Identify(killer, guid)
    local player = ns.SafeGUID(guid)
    if player then
        killer.guid, killer.player = player, true
    else
        killer.npcID = ns.NpcID(guid)
    end
    return killer
end

-- The token the victim is on: the user, or a group member.
local function UnitFor(guid)
    if guid == ns.ownGUID then return "player" end
    return ns.Units.Each(ns.Units.Group(), function(unit)
        if ns.Plain(UnitGUID(unit)) == guid then return unit end
    end)
end

-- The foe `target` is to `unit`, if it is one.
local function FoeOn(unit, target)
    if not ns.Plain(UnitExists(target)) or not ns.Plain(UnitCanAttack(unit, target)) then return nil end

    local name = ns.Plain((UnitName(target)))
    if type(name) ~= "string" or name == "" then return nil end
    local killer = Identify({ source = "target", name = name }, UnitGUID(target))
    if not (killer.player or killer.npcID) then return nil end
    if killer.npcID then ns.CreatureNames.Note(killer.npcID, name) end
    -- A player: everything readable about them, while the token still
    -- points at them.
    if killer.player then ns.Characters.ObserveUnit(target) end
    return killer
end

-- The user's target is gone by the time PLAYER_DEAD fires (probe, 14 Oct:
-- Witnesses' Mine), so the last foe it held is kept as the fight goes:
-- { killer, ended }. Combat can end just before the death is told, so it
-- is good for FOE_GRACE seconds past the fight's end.
local FOE_GRACE = 5
local fighting, lastFoe = false, nil

local function NoteFoe()
    local killer = FoeOn("player", "target")
    if killer then lastFoe = { killer = killer } end
end

local function KeptFoe()
    local kept = lastFoe
    lastFoe = nil
    if not kept or (kept.ended and ns.Now() - kept.ended > FOE_GRACE) then return nil end
    local killer = {}
    for key, value in pairs(kept.killer) do killer[key] = value end
    return killer
end

ns.On("PLAYER_REGEN_DISABLED", function()
    fighting, lastFoe = true, nil
    NoteFoe()
end)

ns.On("PLAYER_TARGET_CHANGED", function()
    if fighting then NoteFoe() end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    fighting = false
    if lastFoe then lastFoe.ended = ns.Now() end
end)

-- What the victim was fighting, if anything.
local function Guess(guid)
    local unit = UnitFor(guid)
    if not unit then return nil end
    if unit ~= "player" then return FoeOn(unit, unit .. "target") end

    local killer = FoeOn(unit, "target")
    local kept = KeptFoe()
    return killer or kept
end

--------------------------------------------------------------------------
-- The death recap
--------------------------------------------------------------------------

local function Field(event, key, kind)
    local value = ns.Plain(event[key])
    if type(value) == kind then return value end
    return nil
end

-- The recap names one mob differently from hit to hit ("Plainstrider
-- Thunderhoof", "Plainstrider Wrathlete" for one GUID) while its nameplate
-- says "Plainstrider". The words all its names start with are its name.
local function CommonName(names)
    local words
    for _, name in ipairs(names) do
        local these = {}
        for word in name:gmatch("%S+") do these[#these + 1] = word end
        if not words then
            words = these
        else
            local n = 0
            while n < #words and n < #these and words[n + 1] == these[n + 1] do n = n + 1 end
            for i = #words, n + 1, -1 do words[i] = nil end
        end
    end
    if not words or #words == 0 then return names[1] end
    return table.concat(words, " ")
end

-- The killer from a list of recap events, or nil when the list is unreadable
-- or is not this death's: its killing blow must have hit `victim` within
-- RECAP_SLACK of `at`.
local function Damage(event)
    local kind = Field(event, "event", "string")
    if kind then return kind:find("_DAMAGE", 1, true) ~= nil or kind == "DAMAGE_SHIELD" or kind == "DAMAGE_SPLIT" end
    return Field(event, "causedDeath", "boolean") == true or (Field(event, "overkill", "number") or 0) > 0
        or Field(event, "environmentalType", "string") ~= nil
end

local function Fatality(event)
    local caused = Field(event, "causedDeath", "boolean")
    if caused ~= nil then return caused and 2 or -1 end
    return (Field(event, "overkill", "number") or 0) > 0 and 1 or 0
end

function Deaths.FromRecap(events, victim, at, lifeAfter, acceptFatalTime)
    events = ns.Plain(events)
    if type(events) ~= "table" then return nil end

    local plain = {}
    for i = 1, #events do
        local event = ns.Plain(events[i])
        if type(event) == "table" and Field(event, "destGUID", "string") == victim and Damage(event) then
            local t = Field(event, "timestamp", "number")
            if t and t >= at - RECAP_SLACK and t <= at + RECAP_SLACK and (not lifeAfter or t > lifeAfter) then
                plain[#plain + 1] = event
            end
        end
    end

    -- Prefer the same marker the client uses for its tombstone. Older
    -- recaps without it can still identify their terminal damaging hit.
    local blow, blowTime, strength, tied
    for _, event in ipairs(plain) do
        local time = Field(event, "timestamp", "number")
        local fatal = Fatality(event)
        if fatal >= 0 and (not strength or fatal > strength or (fatal == strength and time > blowTime)) then
            blow, blowTime, strength, tied = event, time, fatal, false
        elseif fatal == strength and time == blowTime and event ~= blow then
            tied = true
        end
    end
    if not blow or tied or (acceptFatalTime and not acceptFatalTime(blowTime)) then return nil end

    local killer = { source = "recap", fatalAt = blowTime,
        periodic = Field(blow, "event", "string") == "SPELL_PERIODIC_DAMAGE" or nil }
    local source = Field(blow, "sourceGUID", "string")
    local selfSourced = source ~= nil and source == victim
    -- Some periodic effects report the victim as the source. Keep the
    -- fatal tick's details without turning the victim into a player killer.
    if source and not selfSourced then Identify(killer, source) end
    if killer.player and strength == 0 then return nil end
    killer.spell = Field(blow, "spellName", "string")
    killer.environment = Field(blow, "environmentalType", "string")

    -- Everyone who hit in the recap, and every name the killer went by.
    local attackers, names, prior = {}, {}, nil
    for _, event in ipairs(plain) do
        local t = Field(event, "timestamp", "number")
        local from = Field(event, "sourceGUID", "string")
        if from and from ~= victim and t <= blowTime then attackers[from] = true end
        local name = Field(event, "sourceName", "string")
        if not selfSourced and name and from and t <= blowTime
            and (from == source or (killer.npcID and ns.NpcID(from) == killer.npcID)) then
            names[#names + 1] = name
        end
        if t < blowTime and from ~= source and from ~= victim and ns.NpcID(from) and name
            and (not prior or t > prior.t) then
            prior = { t = t, npcID = ns.NpcID(from), name = name, spell = Field(event, "spellName", "string") }
        elseif prior and t == prior.t and from ~= source and from ~= victim and ns.NpcID(from) and name then
            prior.tied = true
        end
    end
    killer.attackers = ns.CountKeys(attackers)
    if killer.player then
        killer.name = Field(blow, "sourceName", "string")
    elseif #names > 0 then
        killer.name = CommonName(names)
    end

    if not (selfSourced or killer.name or killer.environment) then return nil end
    if prior and not prior.tied then killer.prior = prior end
    return killer, source
end

ns.Matches.RegisterDeathRecap(Deaths.FromRecap)

-- The recap ID the damage meter keeps for a victim's latest death, if it
-- lists them. Only read outside combat, where its fields are plain.
local function MeterRecapID(guid)
    local meter = C_DamageMeter
    local types = Enum and Enum.DamageMeterType
    if not (meter and meter.GetAvailableCombatSessions and types and types.Deaths) then return nil end

    local ok, sessions = pcall(meter.GetAvailableCombatSessions)
    sessions = ok and ns.Plain(sessions)
    if type(sessions) ~= "table" then return nil end

    -- Any level of this can come back secret, so each is checked on the way.
    local function Table(value)
        value = ns.Plain(value)
        return type(value) == "table" and value or nil
    end

    local best
    for i = 1, #sessions do
        local entry = Table(sessions[i])
        local okS, session = pcall(meter.GetCombatSessionFromID, entry and ns.Plain(entry.sessionID), types.Deaths)
        session = okS and Table(session)
        for _, src in ipairs(session and Table(session.combatSources) or {}) do
            src = Table(src)
            local recapID = src and ns.Plain(src.deathRecapID)
            if src and ns.Plain(src.sourceGUID) == guid and type(recapID) == "number"
                and (not best or recapID > best) then
                best = recapID
            end
        end
    end
    return best
end

local function RecapFor(item)
    local recap = C_DeathRecap
    if not (recap and recap.GetRecapEvents) then return nil end

    -- The user's own death is the latest recap; anyone else's has to be found.
    local id
    if item.guid ~= ns.ownGUID then
        id = MeterRecapID(item.guid)
        if not id then return nil end
    end

    local ok, events = pcall(recap.GetRecapEvents, id)
    if not ok then return nil end
    return Deaths.FromRecap(events, item.guid, item.time, item.previousDeath, function(at)
        local previous, following = item.previousDeath, item.followingDeath
        local difference = math.abs(at - item.time)
        return (not previous or difference < math.abs(at - previous))
            and (not following or difference < math.abs(at - following))
    end)
end

--------------------------------------------------------------------------
-- What the killer looked like
--------------------------------------------------------------------------
--
-- Its rank first: on a plate, a rare or an elite that killed you outranks
-- whatever killed you most. The recap names the killer only once combat
-- is over, when its nameplate has gone, so at the moment of death every
-- creature in sight that could attack is read, by NPC id.

local RANKS = { elite = true, rare = true, rareelite = true, worldboss = true }

local function Ranks()
    local ranks = {}
    local function Read(unit)
        if not ns.Plain(UnitExists(unit)) or not ns.Plain(UnitCanAttack("player", unit)) then return end
        local npcID = ns.NpcID(UnitGUID(unit))
        local rank = npcID and UnitClassification and ns.Plain(UnitClassification(unit))
        if rank and RANKS[rank] then ranks[npcID] = rank end
    end
    Read("target")
    ns.Units.Each(ns.Units.Plates, Read)
    return ranks
end

-- `killer` with the rank its creature was seen at, if one was.
local function Ranked(killer, ranks)
    if killer and killer.npcID then killer.rank = ranks[killer.npcID] end
    return killer
end

--
-- Then its display ID, from a model frame no one sees (probe, 10 Oct:
-- SetCreature(npcID) draws a creature from its id alone, through the
-- creature cache, and GetDisplayInfo gives its display a moment later; a
-- 1 px frame at no alpha loads it too). Not off the target: a model set
-- to a unit reads 0 (probe, 10 Oct), so a creature that comes in several
-- looks is kept as the cache shows it.

-- Open portraits get two early reads, then the same one-second cadence
-- and five-second limit as background capture.
local CAPTURE_POLLS = { 1, 1, 1, 1, 1 }
local PORTRAIT_POLLS = { 0.10, 0.15, 0.75, 1, 1, 1, 1 }

local frame

local function Model()
    if frame == nil then
        local ok, made = pcall(CreateFrame, "PlayerModel", nil, UIParent)
        frame = ok and made or false
        if frame then
            -- Drawn, so it loads, but a pixel off the screen's corner.
            frame:SetSize(1, 1)
            frame:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", -10, 10)
            frame:SetAlpha(0)
        end
    end
    return frame or nil
end

local function SetCreature(model, npcID)
    if not model then return false end
    return pcall(function()
        -- The next creature may need another frame before its display
        -- arrives. Start empty so a read can't return the previous one.
        model:ClearModel()
        model:SetCreature(npcID)
    end)
end

local function DisplayOf(model)
    if not (model and type(model.GetDisplayInfo) == "function") then return nil end
    local ok, display = pcall(model.GetDisplayInfo, model)
    display = ok and ns.Plain(display)
    if type(display) == "number" and display > 0 then return display end
    return nil
end

-- Share a lookup between capture and open cards. A failed card lookup is
-- remembered for this session. A new observation can try that creature again.
local looks, pendingLooks, cardDisplays = {}, {}, {}
local active, looking

local function Look()
    local item = active
    if not item then
        -- Take the first open portrait ahead of background capture, but
        -- leave the model alone until its active lookup has finished.
        local nextLook = 1
        for i, waiting in ipairs(looks) do
            if waiting.foreground then nextLook = i; break end
        end
        item = table.remove(looks, nextLook)
        if item then
            item.polls = item.foreground and PORTRAIT_POLLS or CAPTURE_POLLS
            active = item
        end
    end
    if not item then
        looking = false
        return
    end
    local model = Model()
    local failed = not model or (item.tries == 0 and not SetCreature(model, item.npcID))
    local display = not failed and item.tries > 0 and DisplayOf(model) or nil
    local wait = item.polls[item.tries + 1]
    if failed or display or not wait then
        active = nil
        pendingLooks[item.npcID] = nil
        cardDisplays[item.npcID] = display or false
        for _, resolved in ipairs(item.callbacks) do resolved(display) end
        return Look()
    end
    item.tries = item.tries + 1
    ns.After(wait, Look)
end

local function QueueLook(npcID, resolved, foreground)
    local item = pendingLooks[npcID]
    if not item then
        item = { npcID = npcID, tries = 0, callbacks = {} }
        pendingLooks[npcID] = item
        looks[#looks + 1] = item
    end
    if foreground then item.foreground = true end
    item.callbacks[#item.callbacks + 1] = resolved
    if not looking then
        looking = true
        ns.After(0, Look)
    end
end

-- A card for an older death can verify its saved creature without writing
-- back to the history. Only the fresh display is used on the card.
function Deaths.CardDisplay(npcID, resolved)
    if type(npcID) ~= "number" or npcID <= 0 then return nil, false end
    local display = cardDisplays[npcID]
    if resolved and not display and (display == nil or pendingLooks[npcID]) then
        QueueLook(npcID, resolved, true)
    end
    return cardDisplays[npcID] or nil, pendingLooks[npcID] ~= nil
end

-- The display of the creature `death` is put down to, unless it has one.
function Deaths.LookUp(death)
    if not (death and death.npcID) or death.display then return end
    local npcID = death.npcID
    QueueLook(npcID, function(display)
        if display and not death.display then Deaths.Display(death, npcID, display) end
    end)
end

--------------------------------------------------------------------------
-- Waiting for the recap
--------------------------------------------------------------------------

local pending = {}
local waiting = false
local lastDeath = {}
local recovering, recoveryRoute

-- One pass over the deaths still waiting. Nothing is read in combat: the
-- recap and the meter are secret until it ends.
local function Try()
    if InCombatLockdown() then return end

    local now = ns.Now()
    for i = #pending, 1, -1 do
        local item = pending[i]
        local killer, source
        if item.generation == (ns.wipeGeneration or 0) then killer, source = RecapFor(item) end
        item.tries = item.tries + 1

        if killer and item.forgotten and item.forgotten[killer.guid] then killer = nil end
        if killer then
            -- The nameplate's name beats the recap's, for the same mob.
            local guess = item.guess
            -- Else its kind's name as read off a unit, for a recap that
            -- gave it a surname (CreatureNames.Clean).
            if guess and guess.npcID and guess.npcID == killer.npcID then
                killer.name = guess.name
            elseif killer.npcID and killer.name then
                killer.name = ns.CreatureNames.Clean(ns.Journey.Mine(), killer.npcID, killer.name)
            end
            local prior = killer.prior
            if prior then prior.name = ns.CreatureNames.Clean(ns.Journey.Mine(), prior.npcID, prior.name) end
            if item.death then ns.Sessions.SetKiller(item.death, killer) end
            if item.run then ns.Instances.SetKiller(item.run, killer) end
            Deaths.Confirm(item.history, killer)
            if item.match then
                local friends = C_FriendList
                if killer.player and killer.guid and not ns.AutoAdd.Declined(killer.guid)
                    and not (friends and friends.IsIgnoredByGuid and ns.Plain(friends.IsIgnoredByGuid(killer.guid)) == true) then
                    ns.Matches.SetDeathKiller(item.match, item.matchIndex, ns.Matches.Name(killer.name))
                end
            elseif item.guid == ns.ownGUID and item.told then
                local observed = {}
                for field, value in pairs(killer) do observed[field] = value end
                observed.sourceGUID = source
                ns.Fire("SD_DEATH_RECAP", item.told, observed)
                Deaths.Killer(item.slain, Ranked(killer, item.ranks))
                Deaths.LookUp(item.slain)
            end
            ns.Debug("death of %s: killed by %s (death recap)", item.guid, tostring(killer.name or killer.environment))
            table.remove(pending, i)
        elseif item.tries >= MAX_TRIES or now - item.time > DEADLINE then
            ns.Debug("death of %s: no death recap, keeping %s", item.guid,
                item.guess and "the guess" or "no killer")
            Deaths.LookUp(item.slain)
            table.remove(pending, i)
        end
    end
end

local function Step()
    Try()
    if #pending > 0 then
        ns.After(RETRY_SECONDS, Step)
    else
        waiting = false
    end
end

-- A death in a session is the session's, and one in a dungeon run the
-- run's (Core/Instances.lua, INS-30), with or without a session; the
-- user's own is told as well (SD_YOU_DIED), session or not. `told` is the
-- death as the messages carry it, the same table at the moment and with
-- the recap. None in a battleground (ns.InBattleground): a match's deaths
-- are no session's, no fight with a stranger and no spot on the route.
local function Died(guid)
    local own, battleground = guid == ns.ownGUID, ns.InBattleground()
    if battleground and not own then return end
    local at, where = ns.Now(), ns.Where()
    local match = battleground and where.instanceType == "pvp" and ns.Matches.Current()
    if match and where.instanceID and where.instanceID ~= match.map then match = nil end
    local inside, visit = ns.Instances.Inside()
    if battleground or not inside then visit = nil end
    local mode = battleground and (where.instanceType == "arena" and "arena" or "battleground")
        or ((visit or where.instanceID) and "instance" or "world")
    local capture = ns.CombatStories
    local encounter = own and capture and capture.DeathEncounterID and capture.DeathEncounterID()
    local history = own and Deaths.RecordOwn(at, where, mode, visit, match, encounter)
    if own then recovering, recoveryRoute = history, history and ns.Journey.Kept() end
    local matchIndex = match and ns.Matches.Death(match, at, nil, history and history.id)
    if battleground and not match then return end

    local death = not battleground and ns.Sessions.Death(guid) or nil
    local run = not battleground and ns.Instances.Death(guid, nil, at) or nil
    if not death and not run and not own then return end

    local guess = not battleground and Guess(guid) or nil
    local previous = lastDeath[guid]
    local item = { guid = guid, death = death, run = run, guess = guess, tries = 0, time = at, where = where,
        history = history, match = match, matchIndex = matchIndex, previousDeath = previous and previous.time,
        generation = ns.wipeGeneration or 0 }
    if previous then previous.followingDeath = at end
    for actor, earlier in pairs(lastDeath) do
        if at - earlier.time > RECAP_SLACK * 2 then lastDeath[actor] = nil end
    end
    lastDeath[guid] = item
    if guess and guess.npcID then
        if death then ns.Sessions.SetKiller(death, guess) end
        if run then ns.Instances.SetKiller(run, guess) end
    end
    if history then
        if death then death.deathID = history.id end
        if run then run.deathID = history.id end
    end
    if own and not battleground then
        item.told = { guess = guess, time = item.time, where = item.where, deathID = history and history.id,
            record = history }
        ns.Fire("SD_YOU_DIED", item.told)
        item.slain = Deaths.Died(item.time, item.where, history)
        item.ranks = Ranks()
        Deaths.Killer(item.slain, Ranked(guess, item.ranks))
    end
    pending[#pending + 1] = item
    if not waiting then
        waiting = true
        ns.After(RETRY_SECONDS, Step)
    end
end

-- Neither counts a Feign Death (ns.Feigning, issue #33).
ns.On("PLAYER_DEAD", function()
    if ns.Feigning("player") then return end
    Died(ns.ownGUID)
end)

-- These events establish a change of state. The offer and the exact way
-- back to life need their own evidence.
local function Recovery(release)
    if not recovering or ns.Journey.Kept() ~= recoveryRoute then return end
    if release and UnitIsGhost and ns.Plain(UnitIsGhost("player")) == true then
        recovering.releasedAt = recovering.releasedAt or ns.Now()
        ns.Journey.RecordRevision(recoveryRoute, recovering, "deathHistory")
    elseif UnitIsDeadOrGhost and ns.Plain(UnitIsDeadOrGhost("player")) == false then
        recovering.aliveAt = ns.Now()
        ns.Journey.RecordRevision(recoveryRoute, recovering, "deathHistory")
        recovering, recoveryRoute = nil, nil
    else
        return
    end
    ns.Journey.Touch()
end
ns.On("PLAYER_ALIVE", function() Recovery(true) end)
ns.On("PLAYER_UNGHOST", function() Recovery(false) end)
ns.On("PLAYER_LOGOUT", function() recovering, recoveryRoute = nil, nil end)
ns.On("SD_SETTING_CHANGED", function(_, key, enabled)
    if key == "keepRoute" and not enabled then recovering, recoveryRoute = nil, nil end
end)

ns.RegisterStore("pending death attribution", function(guid)
    if guid == nil then
        pending, lastDeath, recovering, recoveryRoute, lastFoe = {}, {}, nil, nil, nil
    else
        lastDeath[guid] = nil
        for _, item in ipairs(pending) do
            item.forgotten = item.forgotten or {}
            item.forgotten[guid] = true
        end
    end
end)

-- UNIT_DIED carries a readable GUID for group members (feasibility report
-- E5); a stranger's is secret in instances and SafeGUID drops it. The user's
-- own death is PLAYER_DEAD's, so it is not counted twice here.
ns.On("UNIT_DIED", function(_, guid)
    guid = ns.SafeGUID(guid)
    if guid and guid ~= ns.ownGUID and not ns.Feigning(guid) then Died(guid) end
end)

-- Combat over: the earliest the recap can be read.
ns.On("PLAYER_REGEN_ENABLED", Try)

function ns._test.DeathsPending()
    return #pending
end
