-- Campfires (WoW Forever's camps): a minute sat by one, and who sat there
-- too. The diary's first feature in a folder of its own, and the pattern
-- for the rest (.claude/skills/new-feature/folder.md):
--
--   Kind.lua     what a campfire is to the diary: the People row, its
--                icon, the route's list and the recap's moment
--   Text.lua     its words on Your Diary's plates: the slip's, the
--                tooltip's, the caption's
--   Mark.lua     its mark on the plates (a flame on two crossed logs)
--   Slip.lua     its note in the plates' margin ("sat by a campfire")
--   Capture.lua  the countdown watched, and the fire and its sitters
--                written down
--   Dev.lua      its part of /sd testdata (never packaged)
--
-- Everything is registered into the core's and the UI's registries, so no
-- file outside this folder names a campfire. Its own names are on
-- ns.Campfire, made here, the first of its files the TOC loads.
--
-- This file: the "campfire" row on each person who sat there too, the
-- route's list of fires sat by, and the moment that puts them on the
-- plates.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Campfire = {}
ns.Campfire = Campfire

--------------------------------------------------------------------------
-- The People row
--------------------------------------------------------------------------

-- Two overlapping countdowns do not establish the same fire. New rows
-- require a visible player; older rows can attest only to overlapping
-- campfire activity.
ns.Rows.Register("campfire", {
    proximity = true,
    plate = 6,
    moment = function() return true end,
    relationship = function(row)
        if row.context and row.context.nearby == true then return "campfire" end
    end,
    reason = function(row)
        return row.context and row.context.nearby and L["nearby during a campfire stop"] or L["campfire stop"]
    end,
    text = function(row, guid, unplaced)
        local TT = ns.UI.TimelineText
        local them = guid and ns.Characters.Name(guid)
        local subZone = row.context and row.context.subZone
        if subZone == "" or subZone == row.zone then subZone = nil end
        -- The place as one phrase: "in The Barrens", or the subzone's
        -- (which has no id: ns.ZoneIn asks the locale by its name) with
        -- the zone after it, "in Lushwater Oasis, The Barrens".
        local zone = not unplaced and (subZone and ns.ZoneIn(nil, subZone) or TT.Place(row)) or nil
        local within = zone and subZone and row.zone or nil
        local place = within and Fmt(L["%1$s, %2$s"], zone, within) or zone
        if them and row.context and row.context.nearby then
            return ns.UI.Format.You(row.me, place
                and Fmt(L["{You} paused at a campfire %1$s with %2$s nearby##zone"], place, them)
                or Fmt(L["{You} paused at a campfire with %s nearby"], them))
        end
        return ns.UI.Format.You(row.me, place and Fmt(L["{You} paused at a campfire %s##zone"], place)
            or L["{You} paused at a campfire"])
    end,
    icon = "campfire",
})
ns.Style.AddArt("campfire", { "Interface\\Icons\\Spell_Fire_Fire", "Interface\\Icons\\INV_Sword_04" })

--------------------------------------------------------------------------
-- The route's list: a minute sat by one, and its benefits had
--------------------------------------------------------------------------
--
-- WoW Forever's campfires give camp benefits after a minute sat nearby.
-- Capture also recognises shorter rests with corroborating evidence, and
-- keeps successive timers at the same stop together.
--
-- `t` is the first confirmed rest at the stop. New records can also keep
-- the observed rest bounds and whether it overlapped with a sleeping bag.
-- The route keeps the newest 300 campfires per character.

local Journey = ns.Journey
Journey.RegisterList("campfires", { cap = 300 })

-- A campfire sat by on route `j`, here and now unless `where` says
-- otherwise (in ns.Where's shape).
function Campfire.Add(j, t, where, restBeganAt, sleepingBag)
    return Journey.Append(j, "campfires", { t = t, subZone = where and where.subZone or nil,
        zone = where and where.zone or nil, restBeganAt = restBeganAt,
        restEndedAt = restBeganAt and t or nil, sleepingBag = sleepingBag }, where)
end

-- One sat by on the logged-in character's route, while it is kept.
function Campfire.Added(t, where)
    local j = Journey.Kept()
    if not j then return nil end
    return Campfire.Add(j, t, where)
end

-- A character's campfires, oldest first.
function Campfire.List(j)
    return Journey.List(j, "campfires")
end

local SITE_MOMENTS = "campsiteMoments"
Journey.RegisterList(SITE_MOMENTS, { retain = true })

local COMPANIONS = "campfireCompanions"

local function RemoveCompanions(journey, discard)
    local records = Journey.List(journey, COMPANIONS)
    for i = #records, 1, -1 do
        if discard(records[i]) then table.remove(records, i) end
    end
end

Journey.RegisterList(COMPANIONS, {
    cap = 300,
    forget = function(journey, guid)
        RemoveCompanions(journey, function(record) return not guid or record.guid == guid end)
    end,
    prune = function(journey, now)
        local cutoff = ns.Cutoff(now)
        RemoveCompanions(journey, function(record)
            return record.t < cutoff and not ns.Diary.IsDiary(record.guid)
        end)
    end,
})

ns.JourneyRecap.RegisterMoment("campfire-companion", {
    order = 71.5, list = COMPANIONS, readingOnly = true,
})

function Campfire.RecordCompanion(j, fire, guid, proof)
    for _, record in ipairs(Journey.List(j, COMPANIONS)) do
        if record.fire == fire.diaryRecordID and record.guid == guid then return end
    end
    Journey.Append(j, COMPANIONS, { t = fire.t, fire = fire.diaryRecordID, guid = guid,
        seenFrom = proof.first, seenTo = proof.last }, {})
end

function Campfire.HasCompanions(j, fire)
    for _, record in ipairs(Journey.List(j, COMPANIONS)) do
        if record.fire == fire.diaryRecordID then return true end
    end
    return false
end

function Campfire.RecordSiteMoment(j, kind, spellID, name, where, restBeganAt, restEndedAt)
    local record = Journey.Append(j, SITE_MOMENTS, {
        kind = kind, spellID = spellID, name = name, zone = where.zone, subZone = where.subZone,
        t = restEndedAt, restBeganAt = restBeganAt, restEndedAt = restEndedAt,
    }, where)
    if record then ns.Sittings.Note(j, record.t) end
    return record
end

ns.JourneyRecap.RegisterMoment("campsite", { order = 71, list = SITE_MOMENTS, readingOnly = true,
    outingActivity = true, searchTerms = function(record, add)
        add(record.kind == "sleepingBag" and L["A sleeping bag"] or record.name)
    end })

--------------------------------------------------------------------------
-- The recap's moment
--------------------------------------------------------------------------

-- A campfire sat by, where its first minute was done. Its spot is
-- zone-level only; without one, the route's at its time.
--
-- It opens a plate too, but last of everything that does: after a
-- dungeon's door (RANK 5), before a stay (6). It is filler, "kind of
-- unimportant, just filler if we don't have anything better" (the user,
-- 14 Oct), so 5.5 puts it between the two without moving anything else;
-- ranks are only ever compared, never counted.
--
-- Light: with only a small slip ("sat by a campfire") under the caption,
-- or the words saying it where there is no room (the user's choice, 14
-- Oct), a plate of fires and places alone is given a print, not a full
-- slot.
--
-- The player may change or insert one (Core/Custom.lua; .claude/features/
-- custom-cards.md). The slip's words are the user's own and never change, so
-- all that a fire shows besides them is where it was, which the tooltip and the
-- caption's words read from `subZone`: the one line on its form, saved under
-- the name a detected record uses. Its time and level are the page's, as every
-- custom card's are, and `zone` is never read off a plate, so it is not asked.
-- The line's length is kept shorter than a creature's because it goes into the
-- caption's words ("Lushwater Oasis, and a campfire."), whose room is short
-- on a print.
ns.JourneyRecap.RegisterMoment("campfire", { order = 70, list = "campfires", field = "campfire", rank = 5.5,
    light = true,
    custom = {
        label = L["Campfire"],
        heading = L["A campfire"],
        group = "other",
        -- Text.lua's, read when asked: this file loads before it.
        describe = function(fire) return Campfire.Describe(fire) end,
        fields = {
            { key = "subZone", type = "text", most = 40, label = L["Where"],
                hint = L["a camp, a village, an oasis"] },
        },
    } })
