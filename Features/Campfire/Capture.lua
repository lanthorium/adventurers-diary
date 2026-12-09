-- A completed campfire countdown and its nearby observations.
--
-- WoW Forever's campfires give camp benefits after a minute spent sitting
-- near one. While the user sits, "Welcoming Campfire" counts that minute
-- down on them; when it runs out the benefits land, and if they are still
-- sitting a new minute starts a few seconds later (probe, 14 Oct). So:
--
--   a sitting   the countdown, from the moment it appears
--   confirmed   the countdown ran out, or a shorter sitting was supported
--               by the sleeping bag or someone observed resting beside us
--   one fire    a minute done within AGAIN of the last, and close to it,
--               is the same campfire: one record on the route, one row a
--               person, however many minutes they sat
--
-- On confirmation: the route gets the campfire (Kind.lua, while it is kept),
-- and each other player who had their own
-- countdown running while the user's did gets a "campfire" row
-- (Interactions.Add; the row's kind is Kind.lua's). Others are read off
-- the nameplates and the group's tokens: their auras are open to addons
-- out of combat (probe, 14 Oct), and a sitting is out of combat by nature.
-- Once a SWEEP while the user sits, and as a plate comes into view.
-- Nameplates reach further than the fire's warmth. The diary's shared stop
-- needs repeated close-range observations while both countdowns were running.
--
-- The spell IDs are the client's, the same in every language.

local addonName, ns = ...

local Campfire = ns.Campfire

local COUNTDOWN = 1229739   -- "Welcoming Campfire": the minute, counting down
Campfire.COUNTDOWN = COUNTDOWN
local OTHER_COUNTDOWN = 1289723 -- alternate timer, also triggers Camp Benefits
local BAG_REST = 1331671       -- Resting, the Cozy Sleeping Bag's area aura

-- Item-use spells from the Forever client item effects, distinct from
-- the recipe spells that put the items in a bag. See spell 1307227 and
-- item 279981 in the client data for the Basic Campfire Kit, for example.
local FIRES = { [1307227] = true, [1307252] = true, [1307237] = true }
local CONTRIBUTIONS = {
    [1307259] = true, [1307242] = true, [1307172] = true, -- Alchemy
    [1307392] = true, [1307175] = true, [1307261] = true, -- Blacksmithing
    [1307257] = true, [1307226] = true, -- Cooking's feast and oven
    [1307234] = true, [1307223] = true, [1307176] = true, -- Enchanting
    [1307266] = true, [1307385] = true, [1307174] = true, -- Engineering
    [1307244] = true, [1307396] = true, [1307265] = true, -- First Aid
    [1307245] = true, [1307247] = true, [1307246] = true, -- Fishing
    [1307251] = true, [1307248] = true, [1307387] = true, -- Herbalism
    [1307230] = true, [1307395] = true, [1307391] = true, -- Leatherworking
    [1307254] = true, [1307386] = true, [1307264] = true, -- Mining
    [1307229] = true, [1307243] = true, [1307397] = true, -- Skinning
    [1307240] = true, [1307239] = true, [1307393] = true, [1307255] = true, -- Tailoring
}
-- Exact profession benefits from the client spell records. The generic
-- Camp Benefits marker, nearby smoke, and other players' auras cannot
-- identify a particular effect on the diary owner.
local BENEFITS = {
    [1229451] = true, -- Boosted Rest
    [1229513] = true, -- Boosted Intellect
    [1229519] = true, -- Camp Chair critical strike
    [1229718] = true, -- Faction Banner spirit
    [1230164] = true, -- Boosted Attack Power
}
local BENEFIT_GRACE = 2 -- aura gain and timer removal can arrive separately

local SWEEP = 5             -- seconds between looks at the others while sitting
local EARLY = 1             -- gone with more than this left: they stood up
local AGAIN = 10 * 60       -- a minute done this soon after the last...
local NEAR = 0.01           -- ...this close on the zone map is the same fire
local REST_SECONDS = 5      -- a brief stop, rather than crossing a rest area
local FIRE_RANGE = 10       -- yards to corroborate overlapping campfire timers
local NEXT_TIMER = 15       -- the game's next minute can start after a short gap
Campfire.AGAIN = AGAIN

local sitting   -- { id, ends, where, sitters = { [guid] = level or true } } while the countdown runs
local fire      -- the last fire: { at, where, rec, rowed = { [guid] = true } }
local sweeper
local rest -- the recently completed timer, while actual aura gains can arrive
local bag  -- the current sleeping bag rest, possibly overlapping a campfire timer
local SweepBag
local castAt, placed = nil, {}

local function Live()
    return not ns.dbReadOnly and ns.Journey.Kept() or nil
end

local function SpellName(spellID)
    if not (C_Spell and C_Spell.GetSpellName) then return end
    local ok, name = pcall(C_Spell.GetSpellName, spellID)
    if ok then name = ns.Plain(name) end
    if type(name) == "string" and name ~= "" then return name end
end

local function Placed(_, unit, castID, spellID)
    if ns.Plain(unit) ~= "player" then return end
    castID, spellID = ns.Plain(castID), ns.Plain(spellID)
    local kind = FIRES[spellID] and "built" or CONTRIBUTIONS[spellID] and "contributed"
    if not kind or type(castID) ~= "string" or castID == "" then return end
    local j = Live()
    if not j or (IsInInstance and ns.Plain((IsInInstance())) ~= false) then return end
    local now = ns.Now()
    if not castAt or now < castAt or now - castAt > 30 then castAt, placed = now, {} end
    if placed[castID] then return end
    local where, name = ns.Where(), SpellName(spellID)
    if not where.mapID or not name then return end
    if Campfire.RecordSiteMoment(j, kind, spellID, name, where) then placed[castID] = true end
end

local function AurasSecret()
    if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then return false end
    local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
    return not ok or ns.IsSecret(secret) or secret == true
end

-- Whether `unit`'s countdown is running. Read by index: auras are open out
-- of combat, and the calls raise errors rather than lie while they are not
-- (12.1), hence the pcall.
local function Counting(unit)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return false end
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok or aura == nil or ns.IsSecret(aura) then return false end
        local spellID = ns.Plain(aura.spellId)
        if spellID == COUNTDOWN or spellID == OTHER_COUNTDOWN then return true end
    end
    return false
end

local function CloseToFire(unit)
    if UnitDistanceSquared then
        local ok, distance, checked = pcall(UnitDistanceSquared, unit)
        distance = ok and ns.Plain(distance)
        if ok and ns.Plain(checked) == true and type(distance) == "number" then
            return distance >= 0 and distance <= FIRE_RANGE ^ 2
        end
    end
    if CheckInteractDistance then
        local ok, close = pcall(CheckInteractDistance, unit, 3)
        return ok and ns.Plain(close) == true
    end
end

local function Look(unit)
    if not sitting or not UnitIsVisible then return end
    local guid = ns.PlayerGUIDFromUnit(unit, { visible = true })
    if not guid or not ns.Plain(UnitIsPlayer(unit)) then return end
    if not Counting(unit) then return end
    local level = ns.Plain(UnitLevel(unit))
    sitting.sitters[guid] = type(level) == "number" and level > 0 and level or sitting.sitters[guid] or true
    if not CloseToFire(unit) then
        sitting.close[guid] = nil
        return
    end
    local now = ns.Now()
    local proof = sitting.close[guid]
    if not proof or now < proof.last or now - proof.last > SWEEP + 1 then
        proof = { first = now, last = now }
        sitting.close[guid] = proof
    end
    proof.last = now
    if now - proof.first >= REST_SECONDS then
        if not sitting.shared[guid] then ns.Characters.ObserveUnit(unit) end
        sitting.shared[guid] = proof
    end
end

local function Sweep()
    if AurasSecret() then return end
    if bag then SweepBag() end
    if not sitting then return end
    ns.Units.Each(ns.Units.Group(), Look)
    ns.Units.Each(ns.Units.Plates, Look)
    Look("target")
    Look("focus")
    Look("mouseover")
end
Campfire.Sweep = Sweep

local function StopSweeping()
    if sitting or bag then return end
    if sweeper then sweeper:Cancel() end
    sweeper = nil
end

local function Sat(spellID, id, ends)
    if type(id) ~= "number" or type(ends) ~= "number" or (sitting and sitting.id == id) then return end
    sitting = { spellID = spellID, id = id, ends = ends, where = ns.Where(), sitters = {},
        close = {}, shared = {}, beganAt = ns.Now(), journey = Live(), benefits = {}, bag = bag }
    Sweep()
    if not sweeper then sweeper = ns.Every(SWEEP, Sweep) end
end

local function SamePlace(a, b)
    if not a.mapID or a.mapID ~= b.mapID or a.instanceID or b.instanceID then return false end
    if a.x and a.y and b.x and b.y then
        return math.abs(a.x - b.x) <= NEAR and math.abs(a.y - b.y) <= NEAR
    end
    return a.subZone ~= nil and a.subZone == b.subZone
end

local function SameBenefitPlace(a, b)
    return a.mapID and a.mapID == b.mapID and a.x and a.y and b.x and b.y
        and math.abs(a.x - b.x) <= 0.001 and math.abs(a.y - b.y) <= 0.001
end

local function BagAt(b, where)
    if not b or not SamePlace(b.where, where) then return false end
    return not (b.where.x and b.where.y and where.x and where.y) or SameBenefitPlace(b.where, where)
end

local function BagRested(b, where)
    return b and BagAt(b, where) and (b.confirmed or (b.ended or ns.Now()) - b.beganAt >= REST_SECONDS)
end

local function BagAtSitting(settled, where)
    local b = settled.bag
    return b and not b.saved and BagRested(b, where)
        and (b.ended or ns.Now()) - math.max(b.beganAt, settled.beganAt) >= REST_SECONDS
end

local function SaveBag(b)
    if b and b.ended and b.confirmed and not b.saved and b.journey and b.journey == Live() then
        b.saved = Campfire.RecordSiteMoment(b.journey, "sleepingBag", BAG_REST, nil, b.where, b.beganAt, b.ended) ~= nil
    end
end

local function KeepBenefit(settled, gain, where)
    local j = Live()
    if j and settled.journey == j and not settled.saved[gain.spellID]
        and SameBenefitPlace(settled.where, where) then
        if Campfire.RecordSiteMoment(j, "benefited", gain.spellID, gain.name, where) then
            settled.saved[gain.spellID] = true
        end
    end
end

-- A minute sat out: the fire on the route, a row for each who sat too.
local function Completed(settled)
    local now, where = ns.Now(), ns.Where()
    if not where.mapID or where.instanceID then return end
    -- A delayed aura removal can arrive after loading the next area. It
    -- cannot place this countdown or its companions at the new position.
    if settled.where.mapID and not SamePlace(settled.where, where) then return end
    settled.saved = {}
    rest = settled
    for _, gain in ipairs(settled.benefits) do KeepBenefit(settled, gain, where) end
    local journey = Live()
    if fire and fire.journey ~= journey then fire = nil end
    if not fire then
        -- After a /reload the last fire is the route's newest, so a sitting
        -- that spans one is still one campfire.
        local list = Campfire.List(journey)
        local rec = list[#list]
        if rec then
            fire = { at = rec.restEndedAt or rec.t, rec = rec, rowed = {}, journey = journey,
                where = { mapID = rec.mapID, x = rec.x, y = rec.y, subZone = rec.subZone } }
            for guid, rows in pairs(ns.history.interactions) do
                for i = #rows, 1, -1 do
                    local row = rows[i]
                    if row.time < rec.t then break end
                    if row.type == "campfire" and row.me == ns.ownGUID and row.mapID == rec.mapID
                        and row.context and row.context.subZone == rec.subZone then
                        fire.rowed[guid] = true
                        break
                    end
                end
            end
        end
    end
    local sleeping = BagAtSitting(settled, where) or nil
    local lastEnd = fire and fire.rec and fire.rec.restEndedAt
    local newVisit = fire and fire.rec and (not lastEnd or settled.beganAt - lastEnd > NEXT_TIMER)
        and (sleeping or next(settled.shared) or fire.rec.sleepingBag or Campfire.HasCompanions(journey, fire.rec))
    if not fire or now < fire.at or now - fire.at > AGAIN or not SamePlace(fire.where, where)
        or (journey and not fire.rec) or newVisit then
        fire = { where = where, rowed = {}, journey = journey, rec = journey and settled.journey == journey
            and Campfire.Add(journey, now, where, settled.beganAt, sleeping) or nil }
        ns.Debug("campfire in %s", tostring(where.subZone or where.zone))
    end
    fire.at = now
    if fire.rec and journey and settled.journey == journey then
        local record = fire.rec
        if record.restBeganAt and (record.restEndedAt ~= now or sleeping and not record.sleepingBag) then
            record.restEndedAt, record.sleepingBag = now, record.sleepingBag or sleeping
            ns.Journey.Revise(journey, "campfires", record)
        end
        if sleeping and record.sleepingBag then settled.bag.saved = true end
        for guid, proof in pairs(settled.shared) do Campfire.RecordCompanion(journey, record, guid, proof) end
    end
    for guid, level in pairs(settled.sitters) do
        if not fire.rowed[guid] then
            fire.rowed[guid] = true
            ns.Interactions.Add(guid, "campfire", { where = where,
                theirLevel = type(level) == "number" and level or nil,
                context = { subZone = where.subZone, nearby = true } })
        end
    end
end

local function FinishSitting(done)
    local settled = sitting
    sitting = nil
    StopSweeping()
    if done or next(settled.shared) or BagAtSitting(settled, settled.where) then Completed(settled) end
    SaveBag(settled.bag)
end

local function ObserveBenefits(info)
    if not sitting and not rest then return end
    local after = GetTime()
    if rest and after > rest.ends + BENEFIT_GRACE then rest = nil end
    local opportunity = sitting or rest
    if not opportunity or after < opportunity.ends - EARLY or after > opportunity.ends + BENEFIT_GRACE then return end
    local additions = ns.Plain(info.addedAuras)
    if type(additions) ~= "table" then return end
    for _, aura in ipairs(additions) do
        aura = ns.Plain(aura)
        if type(aura) == "table" then
            local spellID, id = ns.Plain(aura.spellId), ns.Plain(aura.auraInstanceID)
            if BENEFITS[spellID] and type(id) == "number" then
                local name = ns.Plain(aura.name)
                if type(name) ~= "string" or name == "" then name = SpellName(spellID) end
                if name then
                    local gain, where = { spellID = spellID, name = name }, ns.Where()
                    if SameBenefitPlace(opportunity.where, where) then
                        if opportunity == rest then
                            KeepBenefit(rest, gain, where)
                        else
                            opportunity.benefits[#opportunity.benefits + 1] = gain
                        end
                    end
                end
            end
        end
    end
end

local function ReadCountdown(spellID)
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
    if not ok or ns.IsSecret(aura) then return nil, false end
    return aura, aura == nil or (type(aura) == "table" and type(ns.Plain(aura.auraInstanceID)) == "number")
end

local function ChangedBag()
    local aura, readable = ReadCountdown(BAG_REST)
    if not readable then return end
    local id = aura and ns.Plain(aura.auraInstanceID)
    if bag and bag.id == id then return end
    if bag then
        bag.ended = ns.Now()
        bag.confirmed = bag.confirmed or BagRested(bag, ns.Where())
        if not sitting or sitting.bag ~= bag then SaveBag(bag) end
        bag = nil
    end
    local journey = id and Live()
    if journey then
        local where = ns.Where()
        if where.mapID and not where.instanceID then
            bag = { id = id, beganAt = ns.Now(), where = where, journey = journey }
            if sitting and BagAt(bag, sitting.where) then sitting.bag = bag end
            if not sweeper then sweeper = ns.Every(SWEEP, Sweep) end
        end
    end
    StopSweeping()
end

SweepBag = function()
    local aura, readable = ReadCountdown(BAG_REST)
    if readable and aura and ns.Plain(aura.auraInstanceID) == bag.id and not bag.confirmed then
        bag.confirmed = BagRested(bag, ns.Where())
    end
end

-- The countdown on the user: begun, or gone. `info` is UNIT_AURA's.
local function Changed(info)
    if AurasSecret() or ns.IsSecret(info) then return end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    if not info or ns.Plain(info.isFullUpdate) == true then
        local spellID = sitting and sitting.spellID or COUNTDOWN
        local aura, readable = ReadCountdown(spellID)
        if not readable then return end
        local id = aura and ns.Plain(aura.auraInstanceID)
        if sitting and sitting.id ~= id then
            FinishSitting(GetTime() >= sitting.ends - EARLY)
        end
        if not aura and not sitting then
            spellID = spellID == COUNTDOWN and OTHER_COUNTDOWN or COUNTDOWN
            aura, readable = ReadCountdown(spellID)
            id = readable and aura and ns.Plain(aura.auraInstanceID)
        end
        if id and not (sitting and sitting.id == id) then
            Sat(spellID, id, ns.Plain(aura.expirationTime))
        end
        ChangedBag()
        return
    end
    ObserveBenefits(info)
    if sitting then
        for _, id in ipairs(ns.Plain(info.removedAuraInstanceIDs) or {}) do
            if ns.Plain(id) == sitting.id then
                Sweep()
                FinishSitting(GetTime() >= sitting.ends - EARLY)
                break
            end
        end
    end
    for _, aura in ipairs(ns.Plain(info.addedAuras) or {}) do
        local spellID = not ns.IsSecret(aura) and ns.Plain(aura.spellId)
        if not sitting and (spellID == COUNTDOWN or spellID == OTHER_COUNTDOWN) then
            Sat(spellID, ns.Plain(aura.auraInstanceID), ns.Plain(aura.expirationTime))
        end
    end
    ChangedBag()
end

local function ResetWorld()
    sitting, rest, bag, castAt, placed = nil, nil, nil, nil, {}
    StopSweeping()
end

local function LeaveWorld()
    if sitting and not AurasSecret() then FinishSitting(false) end
    if bag and not AurasSecret() then
        bag.ended = ns.Now()
        bag.confirmed = bag.confirmed or BagRested(bag, ns.Where())
        SaveBag(bag)
    end
    ResetWorld()
end

ns.On("PLAYER_LEAVING_WORLD", LeaveWorld)
ns.On("PLAYER_LOGOUT", LeaveWorld)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then
        rest, bag = nil, nil
        if sitting then sitting.journey, sitting.benefits, sitting.bag = nil, {}, nil end
        StopSweeping()
    end
end)
ns.On("UNIT_SPELLCAST_SUCCEEDED", Placed)

-- The user's auras only: ns.On would hear every nameplate's too, and in a
-- crowd those come many a second.
local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_AURA", "player")
frame:SetScript("OnEvent", function(_, _, unit, info)
    if ns.Plain(unit) ~= "player" or not ns.ownGUID then return end
    Changed(info)
end)

ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit)
    unit = ns.Plain(unit)
    if sitting and type(unit) == "string" and not AurasSecret() then Look(unit) end
end)

ns.On("PLAYER_ENTERING_WORLD", function() Changed(nil) end)

function ns._test.Campfire()
    return { sitting = sitting, fire = fire, sweeper = sweeper,
        reset = function() fire = nil; ResetWorld() end }
end
