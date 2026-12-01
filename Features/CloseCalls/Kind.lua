-- Close calls (JRN-25): out of a fight alive, and only just. A feature in
-- a folder of its own (.claude/skills/new-feature/folder.md):
--
--   Kind.lua     the route's combat records, their confirmation by the
--                player, and the recap's moments
--   Text.lua     its words: the level's prose, the plates' caption, the
--                cross's and the card's tooltips, the card's heading, tag
--                and deed
--   Mark.lua     its mark on the plates (the death's cross in outline)
--   Card.lua     the creature that nearly got you, on the killer card
--                (Features/Deaths/Card.lua, worn as a face of its own:
--                the heading, the tag, the chart, VITALS), the pass that
--                chooses it over the plate and its note in the margin;
--                the witnesses' card charts a rescue with VITALS
--   Capture.lua  the observed end of an outdoor fight
--   Dev.lua      its part of /sd testdata: the made-up route's close
--                calls (never packaged)
--
-- Everything is registered into the core's and the UI's registries, or
-- worn on Deaths' card through its face (Deaths' Card.RegisterFace), so no
-- file outside this folder names a close call's list, words or card. Its
-- own names are on ns.CloseCalls, made here, the first of its files the
-- TOC loads.
--
-- What stays core, because it is the diary's substrate and not this
-- feature's detection:
--   - the creature names read off units for a while (Core/
--     CreatureNames.lua: Note, Of, j.names): the judge notes every foe it
--     reads, and this list is registered `readNames`, so CreatureNames.Of
--     takes a creature's name from it where none was read lately;
--   - a creature's name in a sentence (Text.KillerName) and the health
--     left held together (Text.Health): the witnesses say theirs with
--     them too;
--   - the fight's start and end on the route (Journey.FightStart/End,
--     Capture/Journey.lua) and the route's gate (Journey.Kept);
--   - the card itself, Deaths' (Features/Deaths/Card.lua): this feature
--     wears it.
--
-- This file: the route's list of close calls, its writers and readers,
-- and the moment that puts them on the plates.

local addonName, ns = ...

local CloseCalls = {}
ns.CloseCalls = CloseCalls

local Journey = ns.Journey
local L, Fmt = ns.L, ns.Fmt

--------------------------------------------------------------------------
-- Combat observations and the close calls the player keeps.
--------------------------------------------------------------------------
--
-- `observedFight` identifies a mapped survival observation. Older records
-- have `took` or `estimatedPct` from the meter. These give the Day map a
-- combat mark until the player confirms or edits the fight. Keep the
-- original time and position beneath any edits. The usual route cap
-- applies to automatic records and never expires the player's changes.

local LIST = "closeCalls"
Journey.RegisterList(LIST, { cap = 300, readNames = true })

function CloseCalls.RecordFight(j, rec, where)
    rec.observedFight = true
    return Journey.Append(j, LIST, rec, where)
end

-- A character's close calls, oldest first.
function CloseCalls.List(j)
    return Journey.List(j, LIST)
end

function CloseCalls.ContextOnly(call)
    if call.customOf or not (call.observedFight or type(call.took) == "number" or call.estimatedPct) then return false end
    for key in pairs(call.custom or {}) do
        if key ~= "hidden" then return false end
    end
    return true
end

-- Older meter data used pct for an estimate. A later player edit is the
-- only health value to use on a card from one of those records.
function CloseCalls.HealthPct(call)
    local original = call.customOf or call
    local chosen = original.custom and original.custom.pct
    if type(chosen) == "number" and type(call.pct) == "number" then return call.pct end
    if not original.took and not original.estimatedPct and type(call.pct) == "number" then return call.pct end
end

function CloseCalls.CreatureFact(call, field)
    local original = call.customOf or call
    if not (original.took or original.estimatedPct) or original.observedFight
        or original.custom and original.custom[field] ~= nil then
        return call[field]
    end
    return nil
end

function CloseCalls.SameRecord(a, b)
    return a and b and (a.customOf or a) == (b.customOf or b)
end

function CloseCalls.Match(j, started, ended, mapID)
    if type(started) ~= "number" or type(ended) ~= "number" or type(mapID) ~= "number" then return nil end
    local match
    for _, saved in ipairs(CloseCalls.List(j)) do
        if saved.t == ended and saved.mapID == mapID and type(saved.seconds) == "number"
            and ended - saved.seconds == started and not CloseCalls.ContextOnly(saved) then
            local call = ns.Custom.Read(saved)
            if call and match then return nil end
            match = call or match
        end
    end
    return match
end

--------------------------------------------------------------------------
-- The recap's moment
--------------------------------------------------------------------------

-- JRN-25: a fight left with almost no health, where it ended. It ranks
-- with a death (3): the same fight, nearly lost, is worth a plate as much
-- as one lost. Full: its card goes in the margin. The player may change or
-- insert one (Core/Custom.lua), by everything its card shows: its creature,
-- its level (-1 the skull) and type, how many it was against and the health
-- left, if they chose to supply it.
local inferredFields = { "name", "npcID", "display", "rank", "foeLevel", "foes" }

ns.JourneyRecap.RegisterMoment("close", { order = 20, list = LIST, field = "call", rank = 3,
    contextOnly = CloseCalls.ContextOnly,
    encounterName = function(call) return CloseCalls.CreatureFact(call, "name") end,
    gather = function(j, a, b, e)
        for _, saved in ipairs(CloseCalls.List(j)) do
            if saved.t >= a and saved.t < b then
                local call = ns.Custom.Read(saved)
                if call then e.closeCalls[#e.closeCalls + 1] = call
                else e.hidden[#e.hidden + 1] = { kind = "close", rec = saved } end
            end
        end
    end,
    moment = function(j, call, Own)
        if CloseCalls.ContextOnly(call) then
            return { kind = "fightcontext", t = call.t, call = call, mapObservation = true }, call.mapID, call.x, call.y
        end
        local map, x, y = Own(j, call.mapID, call.x, call.y, call.t)
        return { kind = "close", t = call.t, call = call }, map, x, y
    end,
    custom = {
        creature = "name",
        label = L["Close Call"],
        heading = L["A close call"],
        group = "combat",
        -- A line of a menu, where a spot merges several or one is hidden: the
        -- the player's health or the time tells apart two fights with one creature.
        describe = function(call)
            local name = CloseCalls.CreatureFact(call, "name") or L["A close call"]
            local pct = CloseCalls.HealthPct(call)
            if pct then return Fmt(L["%1$s, %2$d%% health"], name, pct) end
            if call.t then return Fmt(L["%1$s, %2$s"], name, ns.UI.Format.At(call.t, ns.Now())) end
            return name
        end,
        confirm = function(j, saved, changes)
            if not CloseCalls.ContextOnly(saved) then return false end
            for _, rec in ipairs(CloseCalls.List(j)) do
                if rec == saved and not changes.hidden then
                    changes.confirmed = true
                    if saved.pct ~= nil then changes.pct = false end
                    if not saved.observedFight then
                        for _, key in ipairs(inferredFields) do
                            if saved[key] ~= nil then changes[key] = false end
                        end
                    end
                    return true
                end
            end
            return false
        end,
        values = function(values, saved)
            if not CloseCalls.ContextOnly(saved) then return end
            values.pct = nil
            if not saved.observedFight then
                for _, key in ipairs(inferredFields) do values[key] = nil end
            end
        end,
        fields = {
            { key = "name", type = "text", label = L["Creature"] },
            { key = "foeLevel", type = "number", min = -1, max = 99, label = L["Level"], hint = L["-1 for a skull"] },
            -- Saved as `rank`, what a detected record calls it. Neither ticked is
            -- a common creature. Only these two can be chosen (the user, 1 Nov:
            -- no boss here, and no rare elite); a detected record's other ranks
            -- stay as detected until the player ticks one (Core/Custom.lua).
            { key = "rank", type = "choice", values = { "rare", "elite" }, label = L["Type"],
                names = { rare = L["Rare"], elite = L["Elite"] } },
            { key = "foes", type = "number", min = 1, max = 99, label = L["How many"] },
            { key = "pct", type = "number", min = 0, max = 100, label = L["Health left"], hint = L["%"] },
            { key = "description", type = "text", most = 140, label = L["Description"] },
        },
    } })
