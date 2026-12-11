-- SPDX-License-Identifier: GPL-3.0-or-later
-- English realization of typed verb phrases. No event-to-paragraph templates.
-- Other locales stay on their existing complete writer, not translated English.
local _, ns = ...
local M, Text, L = ns.CompositionalMeaning, ns.UI.JourneyText, ns.L
local E = { verbs = {} }
M.English = E
local Fmt = ns.Fmt

function E.Register(key, spec)
    assert(type(key) == "string" and not E.verbs[key], "Duplicate grammatical verb")
    assert(type(spec) == "table" and type(spec.past) == "string" and type(spec.ing) == "string", "Invalid grammatical verb")
    E.verbs[key] = spec
end

local numbers = { L["one"], L["two"], L["three"], L["four"], L["five"], L["six"], L["seven"], L["eight"], L["nine"], L["ten"] }
local function List(values)
    if #values == 1 then return values[1] end
    if #values == 2 then return Fmt(L["%1$s and %2$s"], values[1], values[2]) end
    local first = {}
    for i = 1, #values - 1 do first[i] = values[i] end
    return Fmt(L["%1$s and %2$s"], table.concat(first, ", "), values[#values])
end
E.List = List

-- Number belongs to the produced item, not mechanically to its final word.
-- Paired wearable names are plural-only even when one inventory item exists.
local paired = { boots=true, bracers=true, gloves=true, gauntlets=true, leggings=true,
    trousers=true, pants=true, breeches=true, greaves=true, goggles=true }
local function Counted(n, label)
    local head, rest = label:match("^(.-)( [Oo][Ff] .+)$")
    head = head or label
    local last = (head:match("(%a+)$") or ""):lower()
    if paired[last] then
        return Fmt(n == 1 and L["one pair of %s"] or L["%1$s pairs of %2$s"],
            n == 1 and label or (numbers[n] or tostring(n)), label)
    end
    local word = Text.ItemWord(n, head) .. (rest or "")
    return Fmt(L["%1$s %2$s"], numbers[n] or tostring(n), word)
end

local function Noun(object)
    local label = Text.Written(object.label)
    if label == "" or label:find("[\r\n]") then return end
    if object.mode == "quote" then return Fmt(L["“%s”"], label) end
    if object.mode == "indefinite" then
        if Text.IndefiniteItem then return Text.IndefiniteItem(label) end
        return Fmt(label:lower():match("^[aeiou]") and L["an %s##item"] or L["a %s##item"], label)
    end
    if object.mode == "number" then return tostring(object.quantity) end
    if object.quantity then
        return Counted(object.quantity, label)
    end
    return label
end

function E.VP(unit, aspect)
    local spec = E.verbs[unit.verb]
    if not spec then return nil, "unknown-verb" end
    local words = {}
    for _, object in ipairs(unit.objects) do
        local noun = Noun(object)
        if not noun then return nil, "noun" end
        words[#words + 1] = noun
    end
    if #words == 0 or #words > 4 then return nil, "noun-list" end
    local form = aspect == "ing" and spec.ing or spec.past
    if spec.recipient then
        local recipient = unit.recipient
        local name = recipient and Text.Written(recipient.label)
        if not name or name == "" or name:find("[\r\n]") then return nil, "missing-recipient" end
        return Fmt(form, List(words), name)
    end
    if unit.recipient then return nil, "unexpected-recipient" end
    return Fmt(form, List(words))
end

local function SharedVerb(units)
    local verb, objects = units[1].verb, {}
    if not E.verbs[verb].sharedObjects then return end
    for _, unit in ipairs(units) do
        if unit.verb ~= verb or unit.recipient then return end
        for _, object in ipairs(unit.objects) do objects[#objects + 1] = object end
    end
    return E.VP({ verb = verb, objects = objects }, "past")
end

local function Sentence(units, kind, place, licenses)
    local phrases = {}
    for i, unit in ipairs(units) do
        local words = E.VP(unit, kind == "after" and i < #units and "ing" or "past")
        if not words then return end
        phrases[i] = words
    end
    if kind == "coordinate" then
        if not licenses.coordinate then return end
        local words = SharedVerb(units) or List(phrases)
        return place and Fmt(L["%1$s, I %2$s."], Text.Capital(place), words) or Fmt(L["I %s."], words)
    elseif kind == "after" then
        if not licenses.after then return end
        local background = {}
        for i = 1, #phrases - 1 do background[i] = phrases[i] end
        return place and Fmt(L["After %1$s %2$s, I %3$s."], List(background), place, phrases[#phrases])
            or Fmt(L["After %1$s, I %2$s."], List(background), phrases[#phrases])
    elseif kind == "single" and #units == 1 then
        return place and Fmt(L["%1$s, I %2$s."], Text.Capital(place), phrases[1]) or Fmt(L["I %s."], phrases[1])
    end
end

-- Candidates contain meanings until this point. Failed morphology or a long
-- construction informs planning; it is not repaired by editing finished prose.
function E.Candidates(units, place, licenses, options)
    local candidates = {}
    local kinds = #units == 1 and { "single" } or { "coordinate", "after" }
    for _, kind in ipairs(kinds) do
        if not options or not options.simple or kind ~= "after" then
            local text = Sentence(units, kind, place, licenses)
            if text and #text <= M.limits.sentenceBytes then
                local cost = 10 + math.max(0, #text - 125) / 18 + math.max(0, #units - 2) * 7
                if kind == "after" then
                    -- An outcome can take the main clause, but two ordinary
                    -- errands do not need a more elaborate temporal treatment.
                    local gain = units[#units].salience - units[1].salience
                    cost = cost + (gain >= 25 and -2 or 5)
                end
                candidates[#candidates + 1] = { text = text, form = kind, units = units, cost = cost }
            end
        end
    end
    return candidates
end
