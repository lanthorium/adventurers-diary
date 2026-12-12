-- A sitting supplies dates and coverage. Recorded work supplies the reason
-- to join consecutive sittings or divide one at a change of pursuit.
local _, ns = ...
local Periods = {}
ns.ChapterPeriods = Periods

local NEARBY_WORK = 3 * ns.DAY
local SAME_WORK = 14 * ns.DAY
local HAND_IN_SPACING = 3 * 60
local SUSTAINED_WORK = 12 * 60
local MATCH_TIME = 20 * 60

-- A few incidental crafts, fights or quick matches are common during
-- other work. Establish that activity within a sitting before using it
-- to connect sittings or compete with another pursuit.
local function Sustained(signals, checkpoint)
    local groups, questing, handIns = {}, {}, {}
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        local area = signal.zone or signal.area
        if signal.kind == "quest" and area then
            if signal.progress then
                local localWork = ns.ListFor(questing, signal.base)
                -- A lone partial update can share the focus. False marks
                -- more substantial local quest evidence.
                if signal.minorProgress and localWork[area] == nil then
                    localWork[area] = signal
                else
                    localWork[area] = false
                end
            elseif signal.handIn and signal.arc then
                -- Linked local outcomes can orient a mixed reading even
                -- when they cannot establish where the quest work began.
                local arcs = ns.ListFor(ns.ListFor(handIns, signal.base), area)
                local first = arcs[signal.arc]
                if not first then
                    arcs[signal.arc] = signal
                elseif first.id ~= signal.id then
                    first.linkedLocalHandIn, signal.linkedLocalHandIn = true, true
                end
            end
        end
    end
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        local kind = signal.kind
        local questZones = questing[signal.base]
        -- Pickups can recur all the way through a quest outing. Local
        -- objective completion or repeated quest work still takes precedence.
        if signal.gathering and (not signal.zone or questZones and questZones[signal.zone] == false) then
            signal.incidental = true
        elseif kind == "profession" or kind == "world-pvp" or kind == "battleground" then
            local base = groups[signal.base]
            if not base then base = {}; groups[signal.base] = base end
            local key = signal.gathering and (signal.key .. ":" .. signal.zone) or signal.key
            local group = base[key]
            if not group then
                group = { first = signal.at, count = 0, seconds = 0 }
                base[key] = group
            end
            group.count, group.last = group.count + 1, signal.at
            group.seconds = group.seconds + (signal.seconds or 0)
            signal.group = group
        end
    end
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        local group = signal.group
        if group then
            if signal.kind == "battleground" then
                signal.incidental = group.count < 2 or group.seconds < MATCH_TIME
            else
                signal.incidental = group.count < 3 or group.last - group.first < SUSTAINED_WORK
            end
            if signal.gathering and not signal.incidental then
                local questZones = questing[signal.base]
                local update = questZones and questZones[signal.zone]
                if update then
                    -- The quest still belongs to the reading. Its one step
                    -- does not decide the chapter before sustained gathering.
                    update.incidental = true
                    if update.opening and update.opening.base == signal.base then
                        update.opening.incidental = true
                    end
                end
            end
        end
    end
end

local function SameQuest(a, b)
    return a.kind == "quest" and b.kind == "quest" and a.id == b.id
        and a.cycle and a.cycle == b.cycle
end

local function Related(a, b)
    return SameQuest(a, b) or (a.arc and a.arc == b.arc and a.id ~= b.id and a.step < b.step)
end

local function SameFocus(first, signal)
    local samePlace = first.kind == "quest" and signal.kind == "quest" and first.area
        and first.area == signal.area and not (first.zone and signal.zone)
    return first.key == signal.key or samePlace
end

local function Fits(period, signal)
    -- A separate dungeon visit has its own approach and exit.
    if signal.kind == "instance" and period.first.kind == "instance"
        and (signal.decisive or period.first.decisive) then return false end
    local gap = signal.at - period.last.at
    local previous = period.evidence[signal.id]
    if previous and SameQuest(previous, signal) and gap <= SAME_WORK then return true end
    if previous and previous.handIn and previous.base ~= signal.base and period.distinct == 1 then return false end
    return gap <= NEARBY_WORK and (SameFocus(period.first, signal) or Related(period.last, signal))
end

local function Extend(period, signal)
    period.last, period.tail = signal, signal
    if not period.evidence[signal.id] then period.distinct = period.distinct + 1 end
    period.evidence[signal.id] = signal
    if period.gatheringDates and signal.gathering then
        local day = signal.base.entry
        if not period.gatheringDates[day] then period.gatheringDates[day] = signal end
    end
end

local function Begin(signal, after)
    local first = signal.opening
    if not first or (after and first.at <= after.at) then first = signal end
    local period = { first = first, evidence = {}, distinct = 0, gatheringDates = first.gathering and {} }
    Extend(period, signal)
    return period
end

local function FollowThrough(period, signal)
    if signal.decisive then return true end
    if signal.kind == "profession" or signal.kind == "world-pvp" then
        local prior = 0
        for id in pairs(period.evidence) do
            if id ~= signal.id then prior = prior + 1 end
        end
        return prior >= 2 and signal.at - period.first.at >= SUSTAINED_WORK
    end
    for id, earlier in pairs(period.evidence) do
        if id ~= signal.id and (earlier.progress or signal.progress or earlier.base ~= signal.base
            or signal.at - earlier.at >= HAND_IN_SPACING) then return true end
    end
    return false
end

local function Before(a, b)
    if a.at ~= b.at then return a.at < b.at end
    if a.order ~= b.order then return a.order < b.order end
    if a.key ~= b.key then return a.key < b.key end
    return tostring(a.id) < tostring(b.id)
end

local function Sorted(signals, checkpoint)
    if checkpoint and #signals > 256 then
        -- Absolute days only partition the sort. Civil dates and the
        -- grouping of pursuits are still decided from the actual evidence.
        local buckets, days = {}, {}
        for _, signal in ipairs(signals) do
            checkpoint()
            local day = math.floor(signal.at / ns.DAY)
            local bucket = buckets[day]
            if not bucket then bucket = {}; buckets[day] = bucket; days[#days + 1] = day end
            bucket[#bucket + 1] = signal
        end
        table.sort(days)
        local ordered, ties = {}, false
        for _, day in ipairs(days) do
            checkpoint()
            local bucket = buckets[day]
            table.sort(bucket, Before)
            for i, signal in ipairs(bucket) do
                checkpoint()
                -- Preserve the existing order between equivalent signals.
                -- Sorting separate buckets may order those ties differently.
                if i > 1 and not Before(bucket[i - 1], signal) then ties = true; break end
                ordered[#ordered + 1] = signal
            end
            if ties then break end
        end
        if not ties then return ordered end
    end
    table.sort(signals, Before)
    return signals
end

function Periods.Find(signals, checkpoint)
    signals = Sorted(signals, checkpoint)
    Sustained(signals, checkpoint)
    local periods, active, pending = {}, nil, {}
    local progress, handIns = {}, {}
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        if signal.handIn and signal.cycle then handIns[signal.id .. ":" .. signal.at] = true end
    end
    for _, signal in ipairs(signals) do
        if checkpoint then checkpoint() end
        local quest = signal.cycle and signal.kind == "quest" and (signal.id .. ":" .. signal.cycle)
        local worked = quest and progress[quest]
        if quest and signal.progress then progress[quest] = signal.key end
        local duplicate = signal.handIn and not signal.cycle and handIns[signal.id .. ":" .. signal.at]
        -- An errand to hand in completed work keeps its actual location,
        -- but cannot establish local questing at the destination.
        if worked and signal.handIn and worked ~= signal.key then
            local prior = active and active.evidence[signal.id]
            if prior and SameQuest(prior, signal) and signal.at - active.last.at <= SAME_WORK then
                Extend(active, signal)
            end
        elseif not signal.incidental and not duplicate then
            if not active then
                active = Begin(signal)
                periods[#periods + 1] = active
            elseif signal.seed then
                -- Starts whose later work is known can orient an otherwise
                -- empty opening. Only later evidence can confirm a change.
            elseif Fits(active, signal) then
                Extend(active, signal)
                pending = {}
            elseif SameFocus(active.first, signal) or (active.last.ends and active.last.ends <= signal.at) then
                active, pending = Begin(signal, active.last), {}
                periods[#periods + 1] = active
            else
                local candidate = pending[signal.key]
                local arcKey = signal.arc and ("arc:" .. signal.arc)
                if not candidate and arcKey then candidate = pending[arcKey] end
                if not candidate or not Fits(candidate, signal) then candidate = Begin(signal, active.last) end
                local close = candidate.first.at - active.last.at <= NEARBY_WORK
                    or candidate.first.base == active.last.base
                if FollowThrough(candidate, signal) then
                    if close then active.tail = candidate.first end
                    active, pending = candidate, {}
                    Extend(active, signal)
                    periods[#periods + 1] = active
                else
                    Extend(candidate, signal)
                    pending[signal.key] = candidate
                    if arcKey then pending[arcKey] = candidate end
                    if close then active.tail = signal end
                end
            end
        end
    end
    return periods
end
