-- "Seen nearby": REU-5's reunion toast, and "last seen at ... in ...".
--
-- The unit tokens that can name another player without sightings existing
-- yet: nameplates as they appear, plus target, focus and mouseover. Session 1
-- verified all of them give a plain GUID for open-world strangers, nameplates
-- even under combat lockdown. Group members are checked on a slow timer too,
-- since a friend grouped with you shows up on none of those reliably.
--
-- A token is not proof of proximity: mousing over a party frame or targeting
-- from it names someone who may be across the map. UnitIsVisible is the
-- client's own "close enough to be drawn" test, and gates everything here
-- (ns.PlayerGUIDFromUnit's `visible`).
--
-- Reunions and last-seen records are for diary entries. Gear capture can also
-- look for a gift on its known recipient. M2's sighting
-- pipeline (Capture/Sightings.lua) now listens to the same events for
-- everyone, deduplicated, frame-budgeted and paused in cities, but runs
-- beside this file rather than through it until the toast is moved over.
-- Until then these handlers still fire in cities.

local addonName, ns = ...

local GROUP_SECONDS = 30

local Nearby = {}
ns.Nearby = Nearby

local VISIBLE = { visible = true }
local DIRECT = { "target", "focus", "mouseover" }
local CONTINUING = { continuingNearby = true }
local ENCOUNTER_GAP = ns.Sightings.ENCOUNTER_GAP

local function DiaryGUID(unit)
    local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
    if not guid or not ns.Diary.IsDiary(guid) then return nil end
    return guid
end

local function Check(unit)
    local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
    if not guid then return end
    if not ns.Diary.IsDiary(guid) then
        ns.GearCapture.Consider(unit, guid)
        return
    end

    local seen, now = ns.db.meta.nearbySeen, ns.Now()
    local last = seen[guid]
    seen[guid] = now
    ns.Characters.Seen(guid)
    ns.PersonPortraits.Observe(unit, guid)
    ns.Fire("SD_REUNION", guid, "nearby", last and now - last <= ENCOUNTER_GAP and CONTINUING or nil)
    ns.GearCapture.Consider(unit, guid)
end

-- Keep an observed encounter alive while the same person is visible. Only
-- the direct events can start a nearby toast. For a group member, seeing
-- them on this scan is already part of meeting up with the group.
function Nearby.ScanGroup()
    if not ns.ownGUID then return end
    local seen, now = ns.db.meta.nearbySeen, ns.Now()
    for guid, last in pairs(seen) do
        if now - last > ENCOUNTER_GAP or not ns.Diary.IsDiary(guid) then seen[guid] = nil end
    end

    ns.Units.Each(ns.Units.Group(), function(unit)
        local guid = DiaryGUID(unit)
        if guid then
            seen[guid] = now
            ns.Characters.Seen(guid)
            ns.PersonPortraits.Observe(unit, guid)
        end
    end)

    if next(seen) then
        local function KeepEncounter(unit)
            local guid = ns.PlayerGUIDFromUnit(unit, VISIBLE)
            if guid and seen[guid] then seen[guid] = now end
        end
        ns.Units.Each(DIRECT, KeepEncounter)
        ns.Units.Each(ns.Units.Plates, KeepEncounter)
    end
    ns.GearCapture.ScanVisible()
end

ns.RegisterStore("nearby encounters", function(guid)
    local seen = ns.db.meta.nearbySeen
    if guid then seen[guid] = nil else wipe(seen) end
end)

ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit)
    unit = ns.Plain(unit)
    if type(unit) == "string" then Check(unit) end
end)

ns.On("PLAYER_TARGET_CHANGED", function() Check("target") end)
ns.On("PLAYER_FOCUS_CHANGED", function() Check("focus") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() Check("mouseover") end)

ns.On("PLAYER_LOGIN", function()
    ns.Every(GROUP_SECONDS, Nearby.ScanGroup)
end)
