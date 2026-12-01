-- Bounded, opt-in client probe. Identifiers are replaced with ordinals
-- that last only until the probe stops. The output stays in game chat.
local _, ns = ...
local frame = CreateFrame("Frame")
local lines, units, casts, first, running = {}, {}, {}, 0, false
local EVENTS = { "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_AURA", "UNIT_TARGET", "INCOMING_RESURRECT_CHANGED",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "RESURRECT_REQUEST" }
local POINTED = { player = true, target = true, focus = true, mouseover = true, pet = true }

local function Token(unit)
    return type(unit) == "string" and (POINTED[unit] or unit:match("^party%d+$"))
end

local function Ordinal(index, id)
    if type(id) ~= "string" or id == "" then return "?" end
    if not index[id] then
        index[id] = (index.n or 0) + 1
        index.n = index[id]
    end
    return tostring(index[id])
end

local function Actor(unit)
    return Token(unit) and Ordinal(units, ns.Plain(UnitGUID(unit))) or "?"
end

local function State(fn, unit)
    return fn and tostring(ns.Plain(fn(unit))) or "?"
end

local function Note(event, detail)
    if #lines == 120 then table.remove(lines, 1) end
    lines[#lines + 1] = ("%0.3f %s %s"):format(GetTime() - first, event, detail)
end

frame:SetScript("OnEvent", function(_, event, a, b, c, d)
    if event == "RESURRECT_REQUEST" then
        Note(event, type(ns.Plain(a)) == "string" and "sender readable" or "sender unavailable")
    elseif event:match("^PLAYER_") then
        Note(event, "dead=" .. State(UnitIsDeadOrGhost, "player") .. " ghost=" .. State(UnitIsGhost, "player"))
    else
        local unit = ns.Plain(a)
        if not Token(unit) then return end
        if event == "UNIT_TARGET" then
            Note(event, "actor=" .. Actor(unit) .. " target=" .. Ordinal(units, ns.Plain(UnitGUID(unit .. "target"))))
        elseif event == "INCOMING_RESURRECT_CHANGED" then
            Note(event, "actor=" .. Actor(unit) .. " incoming=" .. State(UnitHasIncomingResurrection, unit))
        elseif event == "UNIT_AURA" then
            local info = ns.Plain(b)
            local added = type(info) == "table" and ns.Plain(info.addedAuras)
            for _, aura in ipairs(type(added) == "table" and added or {}) do
                aura = ns.Plain(aura)
                local spell = type(aura) == "table" and ns.Plain(aura.spellId)
                if type(spell) == "number" then
                    Note(event, ("recipient=%s spell=%d caster=%s"):format(Actor(unit), spell,
                        Actor(ns.Plain(aura.sourceUnit))))
                end
            end
        else
            local sent = event == "UNIT_SPELLCAST_SENT"
            local cast, spell = ns.Plain(sent and c or b), ns.Plain(sent and d or c)
            if type(spell) == "number" then
                Note(event, ("actor=%s cast=%s spell=%d target=%s"):format(Actor(unit), Ordinal(casts, cast), spell,
                    sent and (type(ns.Plain(b)) == "string" and "readable" or "unavailable")
                    or Ordinal(units, ns.Plain(UnitGUID(unit .. "target")))))
            end
        end
    end
end)

ns.Slash.Register("combatprobe", function(rest)
    if rest == "on" then
        lines, units, casts, first, running = {}, {}, {}, GetTime(), true
        for _, event in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    elseif rest == "off" then
        frame:UnregisterAllEvents()
        units, casts, running = {}, {}, false
    elseif rest == "report" then
        for _, line in ipairs(lines) do ns.Print("%s", line) end
        return
    end
    ns.Print("combatprobe %s. /sd combatprobe report", running and "on" or "off")
end, "/sd combatprobe on | off | report", { dev = true })
