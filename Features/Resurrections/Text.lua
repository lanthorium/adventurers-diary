local _, ns = ...
local Resurrections, Text = ns.Resurrections, ns.UI.JourneyText
local L, Fmt = ns.L, ns.Fmt

local function Name(record, guid)
    local name = Resurrections.RecipientName(record, guid)
    return name and Text.Written(name)
end

local function Spell(record)
    local query = C_Spell and C_Spell.GetSpellName
    if not (query and type(record.spellID) == "number") then return end
    local ok, value = pcall(query, record.spellID)
    local name = ok and ns.Plain(value)
    if type(name) ~= "string" then return end
    name = Text.Written(name)
    return name ~= "" and name or nil
end

function Resurrections.ReincarnationName(record)
    return Spell(record) or L["Reincarnation"]
end

local function Sentence(record, guid, owner)
    local name = Name(record, guid)
    local function Own(words)
        return ns.UI.Format.You(owner, words)
    end
    if record.given then
        local spell = Spell(record)
        if spell then
            return name and Fmt(Own(L["{You} cast %1$s on %2$s."]), spell, name)
                or Fmt(Own(L["{You} cast %s."]), spell)
        end
        return name and Fmt(Own(L["{You} cast a resurrection spell for %s."]), name)
            or Own(L["{You} cast a resurrection spell."])
    end
    if record.recovered then
        return name and Fmt(Own(L["%s brought {you} back to life."]), name)
            or Own(L["{You were} brought back to life."])
    end
    return name and Fmt(Own(L["%s offered to bring {you} back to life."]), name)
        or Own(L["{You} received a resurrection offer."])
end

local function JournalStory(record, guid)
    if record.reincarnated then return Fmt(L["I returned to life with %s."], Resurrections.ReincarnationName(record)) end
    local name = Name(record, guid)
    if record.given then
        local spell = Spell(record)
        if spell then return name and Fmt(L["I cast %1$s on %2$s."], spell, name) or Fmt(L["I cast %s."], spell) end
        return name and Fmt(L["I cast a resurrection spell for %s."], name) or L["I cast a resurrection spell."]
    end
    if record.recovered then
        return name and Fmt(L["%s brought me back to life."], name) or L["I was brought back to life."]
    end
    return name and Fmt(L["%s offered to bring me back to life."], name) or L["Someone offered to bring me back to life."]
end

local function Title(record)
    if record.reincarnated then return Resurrections.ReincarnationName(record) end
    if record.recovered then return L["A resurrection"] end
    if record.given then return L["A resurrection spell"] end
    return L["A resurrection offer"]
end

local function RowWords(row, guid)
    return Sentence(row.context or {}, guid, row.me)
end

ns.Rows.Register(Resurrections.row, {
    plate = 3, icon = "together", text = RowWords, moment = function() return true end,
    anchorID = function(row) return row.context and row.context.id end,
    reason = function(row)
        local record = row.context or {}
        if record.recovered then return L["they resurrected you"] end
        if record.given then return L["you cast a resurrection spell for them"] end
        return L["they offered to resurrect you"]
    end,
})

Text.RegisterLines("resurrection", { at = 70.5, lines = function(e)
    local lines = {}
    for _, record in ipairs(e.resurrections or {}) do
        lines[#lines + 1] = JournalStory(record)
    end
    return #lines > 0 and table.concat(lines, " ") or nil
end, episodes = Text.RecordEpisodes("resurrections", 80, function(record, entry)
    local words = JournalStory(record)
    local name = entry.kind == "day" and record.given and Name(record)
    return { text = words, title = Title(record), at = record.recoveredAt or record.t,
        person = record.guid, actors = not record.given and record.guid and { [record.guid] = true } or nil,
        relationshipDeed = record.recovered and not (record.given or record.reincarnated) and "aid" or nil,
        backgroundAction = record.given and not Name(record),
        priority = record.recovered and 86 or record.given and 80 or 68,
        observed = name and words or nil,
        confirmed = name and Fmt(L["I resurrected %s."], name) or nil,
        confirmLabel = name and Fmt(L["Confirm I resurrected %s"], name) or nil,
        clearConfirmLabel = name and Fmt(L["Clear resurrection confirmation for %s"], name) or nil }
end) })

-- Offers are not recoveries. Recall a confirmed recovery only for the first
-- later cast for the same person, using the living sample's time for order.
local function EarlierRecovery(row, guid, owner)
    local recovery, at, lastCast
    for _, earlier in ipairs(ns.Interactions.For(guid) or {}) do
        if earlier ~= row and earlier.type == Resurrections.row and earlier.me == owner and earlier.time <= row.time then
            local proof = earlier.context or {}
            if proof.given then
                lastCast = math.max(lastCast or earlier.time, earlier.time)
            elseif proof.recovered and type(proof.recoveredAt) == "number" and proof.recoveredAt < row.time
                and (not at or proof.recoveredAt > at) then
                recovery, at = earlier, proof.recoveredAt
            end
        end
    end
    if not recovery or (lastCast and lastCast >= at) then return end
    local anchor = ns.Timeline.Anchor({ kind = "row", row = recovery })
    if anchor then return { anchor = anchor, time = at, source = recovery } end
end

local function Shared(row, guid, owner, add)
    if not row or row.type ~= Resurrections.row or row.me ~= owner then return end
    local context = row.context or {}
    local id = context.id
    local earlier = context.given and EarlierRecovery(row, guid, owner) or nil
    add({ kind = "resurrection", relationship = context.given and "resurrection-given" or "resurrection-received",
        -- A cast can be recalled even when the outcome is unknown. A
        -- confirmed recovery carries more weight on the companion tooltip.
        recollectionWeight = not context.recovered and 3 or nil,
        recollectionFamily = "resurrection",
        relationshipDeed = context.recovered and not context.given and "aid" or nil,
        source = row, at = context.recoveredAt or row.time,
        title = Title(context), priority = 86, earlier = earlier,
        encounterRef = id and "resurrection:" .. id, encounterAt = row.time,
        words = function(_, name)
            local memory
            if earlier then
                name = Text.Written(name)
                if date("%Y-%m-%d", earlier.time) == date("%Y-%m-%d", row.time) then
                    memory = Fmt(L["Earlier that day, %s brought me back to life."], name)
                else
                    memory = Fmt(L["%1$s had brought me back to life on %2$s."], name, ns.UI.Format.DayMonth(earlier.time, row.time))
                end
            end
            return JournalStory(context, guid), memory, earlier and earlier.time
        end })
end

ns.SharedStories.Register(function(item, guid, owner, add)
    Shared(item.row, guid, owner, add)
    for _, child in ipairs(item.all or {}) do Shared(child.row, guid, owner, add) end
end)
