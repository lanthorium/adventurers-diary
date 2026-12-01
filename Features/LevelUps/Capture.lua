-- Level-ups capture: someone seen at a higher level than last time, written
-- as a row of its kind (Kind.lua) on them.
--
-- Every reading of a character lands in Characters.Observe (Core/
-- Characters.lua), which keeps their level and tells a rise as
-- SD_LEVEL_ROSE (guid, from, level): on a live reading only (a backfilled
-- one describes the past), never on a first one (nothing to rise from),
-- after the record is updated. The message is dispatched straight away
-- (ns.Fire), so the row is written inside Observe, where it always was.
--
-- A buffer row for anyone, so a stranger's level-ups are already on their
-- profile when they are added (flow 2), and a timeline moment for a diary
-- entry ("Tester is now level 16"). Timed when it is noticed, which while
-- grouped is the moment it happens (UNIT_LEVEL); otherwise the next time
-- they are seen. The user's own characters are not strangers: an alt in a
-- roster (record.isSelf) and the logged-in character get no row.

local addonName, ns = ...

ns.On("SD_LEVEL_ROSE", function(_, guid, from, level)
    local record = ns.Characters.Get(guid)
    if not record or record.isSelf or guid == ns.ownGUID then return end
    ns.Interactions.Add(guid, "level_up", { context = { from = from, level = level } })
end)

ns.On("SD_PARTY_LEVEL_SEEN", function(_, guid, level)
    local session = ns.Sessions.Current()
    if not session or session.source ~= "group" then return end
    local rows = ns.Interactions.For(guid) or {}
    local now, where = ns.Now(), ns.Where()
    for i = #rows, 1, -1 do
        local row = rows[i]
        local c = row.context
        -- A roster or target read can write the rise just before UNIT_LEVEL.
        -- Only corroborate a single rise already recorded at this second and place.
        if row.type == "level_up" and row.me == session.me and row.time == now
            and c and c.from == level - 1 and c.level == level
            and row.zone == where.zone and row.mapID == where.mapID and row.instanceID == where.instanceID
            and (not row.session or row.session == session.id) then
            if not c.partyLevel then
                row.session, c.partyLevel, c.subZone = session.id, true, where.subZone
                ns.TouchSeen()
                ns.Touch()
            end
            return
        end
    end
end)
