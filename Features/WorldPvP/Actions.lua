local _, ns = ...
local WorldPvP = ns.WorldPvP

-- Forever's interrupt event can identify both sides when its payload is
-- readable. It gives the spell that was stopped and says nothing about
-- earlier attacks. A target selection or cast ending cannot fill either gap.
ns.On("UNIT_SPELLCAST_INTERRUPTED", function(_, unit, _, spellID, interruptedBy)
    unit = ns.Plain(unit)
    local actor = ns.SafeGUID(interruptedBy)
    if type(unit) ~= "string" or not actor or not ns.ownGUID then return end

    local opponent, direction
    if unit == "player" then
        if actor == ns.ownGUID then return end
        opponent, direction = actor, "incoming"
    elseif actor == ns.ownGUID and ns.Plain(UnitCanAttack("player", unit)) == true then
        opponent, direction = ns.PlayerGUIDFromUnit(unit), "outgoing"
    end
    if not opponent or ns.Roster.Has(opponent) or ns.Duelling(opponent, true) then return end
    if IsInInstance and ns.Plain((IsInInstance())) ~= false then return end

    spellID = ns.Plain(spellID)
    if type(spellID) ~= "number" or not (spellID > 0 and spellID < math.huge)
        or spellID ~= math.floor(spellID) then
        spellID = nil
    end
    WorldPvP.ObserveContact(opponent, {
        action = "interrupt",
        direction = direction,
        spellID = spellID,
        time = ns.Now(),
    })
end)
