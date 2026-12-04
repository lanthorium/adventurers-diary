-- Dated equipment keepsakes share the diary's history inset and source links.
local _, ns = ...
local UI, L, Fmt = ns.UI, ns.L, ns.Fmt
local Diary, Format, Days = UI.YourDiary, UI.Format, ns.JourneyDays
local History, Kits = Diary.MemoryHistory, ns.KitKeepsakes
local Pages = {}
Diary.KitPages = Pages

local SLOT = {
    [1] = L["Head##equipment slot"], [2] = L["Neck##equipment slot"], [3] = L["Shoulders##equipment slot"],
    [5] = L["Chest##equipment slot"], [6] = L["Waist##equipment slot"], [7] = L["Legs##equipment slot"],
    [8] = L["Feet##equipment slot"], [9] = L["Wrists##equipment slot"], [10] = L["Hands##equipment slot"],
    [11] = L["First ring"], [12] = L["Second ring"], [13] = L["First trinket"], [14] = L["Second trinket"],
    [15] = L["Back##equipment slot"], [16] = L["Main hand"], [17] = L["Off hand"], [18] = L["Ranged##equipment slot"],
}

local SOURCE = {
    acquisition = L["Read how I got this item"],
    wear = L["Read when I wore this item"],
    encounter = L["Read a fight where I wore this item"],
}

local COMPARISON = {
    equipped = L["Occupied in the later kit"], removed = L["Empty in the later kit"],
    item = L["Different item types"], variant = L["Different variants"], copy = L["Different copies"],
    ["same-copy"] = L["Same physical item"], ["same-variant"] = L["Same variant, copy unknown"],
    ["same-type"] = L["Same item type, variant unknown"], unknown = L["Too little to compare"],
}

local function Sheet(name, rows, rubric)
    return { name = name, rows = rows, kit = true, rubric = rubric or L["My kit then"] }
end

local function Date(at)
    return Fmt(L["%1$s %2$s %3$s##date"], Format.Day(tonumber(date("%d", at))), Format.Month(at), date("%Y", at))
end

local function Counts(kits)
    local counts = {}
    for i = #kits, 1, -1 do
        local kit = kits[i]
        local stamp = counts[kit.at] or { total = 0, order = {} }
        stamp.total = stamp.total + 1
        stamp.order[kit.id] = stamp.total
        counts[kit.at] = stamp
    end
    return counts
end

local function KeptAt(kit, counts)
    local when = Fmt(L["%1$s at %2$s##entry time"], Date(kit.at),
        Fmt(L["%1$s:%2$s:%3$s##clock with seconds"], date("%H", kit.at), date("%M", kit.at), date("%S", kit.at)))
    local stamp = counts[kit.at]
    if stamp and stamp.total > 1 then return Fmt(L["%1$s (kit %2$d)"], when, stamp.order[kit.id]) end
    return when
end

local function ItemName(item)
    if not item or item.state == "unknown" then return L["Slot unreadable"] end
    if item.state == "empty" then return L["Empty##equipment slot"] end
    return item.name or (item.id and Fmt(L["Item %d"], item.id) or L["Item unreadable"])
end

local function Quality(kit)
    local observed, incomplete
    for _, item in pairs(kit.slots) do
        if item.state ~= "unknown" then observed = true end
        if item.state == "partial" or item.state == "unknown" then incomplete = true end
    end
    if not observed then return L["No equipment slots could be read."] end
    if incomplete then return L["Some equipment details were unavailable."] end
end

local function Outing(association)
    if association.entryRef then
        local entry = Diary.OutingByRef(association.entryRef, association.ref)
        if entry and entry.day == association.day then return { outingRef = association.entryRef, at = association.ref } end
    else
        local entry, k = Diary.OutingAt(association.ref)
        local outing = entry and entry.outings[k]
        if outing and entry.day == association.day and Days.ChapterDate(entry, outing).from == association.ref then
            return Diary.OutingDestination(association.ref)
        end
    end
end

local function Open(restore, resolve)
    if restore then return History.OpenChild(restore, resolve) end
    return History.Open(resolve)
end

local function Keep(me, association, restore)
    local kit = Kits.Capture(me, association)
    if not kit then
        ns.Print(L["could not keep this kit. Try again when your character is ready."])
        return false
    end
    UI.RefreshJourneyPage(false)
    return Pages.Open(me, kit.id, restore)
end

local function Evidence(me, id, slot)
    local function Source(kit)
        local destination
        local source = Kits.Source(me, kit.slots[slot], kit.at, function(candidate)
            destination = Diary.SourceDestination(me, candidate.ref, candidate)
            return destination ~= nil
        end)
        return source, destination
    end
    return History.OpenChild("slot:" .. slot, function()
        local kit = Kits.Get(me, id)
        local item = kit and kit.slots[slot]
        if not item then return end
        local rows = {
            { key = "kept", words = KeptAt(kit, Counts(Kits.List(me, kit.day))), readOnly = true },
        }
        if item.lines and #item.lines > 0 then
            rows[#rows + 1] = { key = "details", section = L["Kept item details"],
                words = table.concat(item.lines, "\n"), readOnly = true }
        else
            rows[#rows + 1] = { key = "details", words = L["Item details were unavailable when I kept this kit."], readOnly = true }
        end
        local source = Source(kit)
        if source and SOURCE[source.kind] then
            rows[#rows + 1] = { key = "source", words = SOURCE[source.kind], tool = true, open = function()
                local current = Kits.Get(me, id)
                if not current then return false end
                local fresh, destination = Source(current)
                if not fresh or fresh.ref ~= source.ref or fresh.kind ~= source.kind then return false end
                return destination and Diary.OpenOutingDestination(destination) or false
            end }
        end
        return Sheet(ItemName(item), rows, SLOT[slot])
    end)
end

local function Comparison(me, baseID, otherID, restore)
    return History.OpenChild(restore, function()
        local base, other = Kits.Get(me, baseID), Kits.Get(me, otherID)
        if not (base and other) then return end
        local earlier, later = base, other
        if other.at < base.at or (other.at == base.at and other.id < base.id) then earlier, later = other, base end
        local compared = Kits.Compare(me, earlier.id, later.id)
        if not compared then return end
        local counts = Counts(Kits.List(me))
        local rows = { { key = "dates", words = Fmt(L["Earlier: %1$s\nLater: %2$s"],
            KeptAt(earlier, counts), KeptAt(later, counts)), readOnly = true } }
        local changes, uncertain, matches = {}, {}, {}
        for _, change in ipairs(compared) do
            local status = change.status
            if status ~= "empty" then
                local a, b = ItemName(change.before), ItemName(change.after)
                local words = COMPARISON[status]
                if a == b then words = words .. "\n" .. a
                else words = words .. "\n" .. Fmt(L["Earlier: %1$s\nLater: %2$s"], a, b) end
                if status == "same-copy" and not (change.before.variant and change.after.variant) then
                    words = words .. "\n" .. L["Variant unknown"]
                end
                local bucket = (status == "unknown" or status == "same-type") and uncertain
                    or (status == "same-copy" or status == "same-variant") and matches or changes
                bucket[#bucket + 1] = { key = "change:" .. change.slot, section = SLOT[change.slot], words = words, readOnly = true }
            end
        end
        local function Group(key, title, group)
            if #group == 0 then return end
            rows[#rows + 1] = { key = key, section = title, words = "", readOnly = true }
            for _, row in ipairs(group) do rows[#rows + 1] = row end
        end
        if #changes == 0 then
            rows[#rows + 1] = { key = "no-changes", words = L["No differences could be confirmed."], readOnly = true }
        end
        Group("changes", L["Differences between these kits"], changes)
        Group("uncertain", L["Uncertain comparisons"], uncertain)
        Group("matches", L["Matching items"], matches)
        return Sheet(L["Kit comparison"], rows)
    end)
end

local function ChooseComparison(me, id)
    return History.OpenChild("compare", function()
        if not Kits.Get(me, id) then return end
        local rows, kits = {}, Kits.List(me)
        local counts = Counts(kits)
        for _, kit in ipairs(kits) do
            local other = kit.id
            if other ~= id then
                local key = "kit:" .. other
                rows[#rows + 1] = { key = key, words = KeptAt(kit, counts), action = function()
                    return Comparison(me, id, other, key)
                end }
            end
        end
        if #rows == 0 then rows[1] = { key = "empty", words = L["Keep another kit to compare."], readOnly = true } end
        return Sheet(L["Choose a kit to compare"], rows)
    end)
end

function Pages.Open(me, id, restore)
    return Open(restore, function()
        local kit = me == ns.ownGUID and Kits.Get(me, id)
        if not kit then return end
        local rows, association = {}, kit.association
        if association then
            local linked = { key = "outing", words = Fmt(L["Linked to the outing on %s"], Date(association.day)) }
            if Outing(association) then
                linked.tool = true
                linked.open = function()
                    local destination = Outing(association)
                    return destination and Diary.OpenOutingDestination(destination) or false
                end
            else
                linked.words = linked.words .. "\n" .. L["That outing is no longer available."]
                linked.readOnly = true
            end
            rows[#rows + 1] = linked
        end
        local quality = Quality(kit)
        if quality then rows[#rows + 1] = { key = "quality", words = quality, readOnly = true } end
        if #Kits.List(me) > 1 then
            rows[#rows + 1] = { key = "compare", words = L["Compare with another kit"], tool = true,
                action = function() return ChooseComparison(me, id) end }
        else
            rows[#rows + 1] = { key = "first-kit", words = L["Keep another kit to compare."], readOnly = true }
        end
        if quality and not ns.dbReadOnly then
            rows[#rows + 1] = { key = "retry", words = L["Keep another kit"], tool = true,
                action = function() return Keep(me, association, "retry") end }
        end
        if kit.note then
            rows[#rows + 1] = { key = "note", section = L["Note for this kit"], words = kit.note, readOnly = true, authored = true }
        end
        for _, slot in ipairs(Kits.Slots()) do
            local item, slotID = kit.slots[slot], slot
            local row = { key = "slot:" .. slot, section = SLOT[slot], words = ItemName(item), readOnly = true }
            if item and (item.state == "readable" or item.state == "partial") then
                if item.state == "partial" then row.words = row.words .. "\n" .. L["Details incomplete"] end
                row.icon, row.readOnly = item.icon, nil
                row.action = function() return Evidence(me, id, slotID) end
            end
            rows[#rows + 1] = row
        end
        if not ns.dbReadOnly then
            rows[#rows + 1] = { key = "write", words = kit.note and L["Edit note"] or L["Write a note"], tool = true,
                action = function() Diary.WriteKitNote(me, id, History.Refresh) end }
            rows[#rows + 1] = { key = "remove", words = L["Delete this kit"], tool = true, action = function()
                local book, generation = ns.db, ns.wipeGeneration
                UI.Dialog.Confirm(L["Delete this kit and any note on it? This cannot be undone."], function()
                    if book == ns.db and generation == ns.wipeGeneration and Kits.Get(me, id) == kit and Kits.Remove(me, id) then
                        History.Back()
                        UI.RefreshJourneyPage(false)
                    end
                end, L["Delete this kit"])
            end }
        end
        return Sheet(KeptAt(kit, Counts(Kits.List(me, kit.day))), rows)
    end)
end

function Pages.OpenIndex(restore)
    local me = ns.ownGUID
    return Open(restore, function()
        if not me or me ~= ns.ownGUID then return end
        local rows, kits = {}, Kits.List(me)
        if not ns.dbReadOnly then
            rows[1] = { key = "kit:keep", words = L["Keep this kit"], tool = true,
                action = function() return Keep(me, nil, "kit:keep") end }
        end
        if #kits == 0 then
            rows[#rows + 1] = { key = "empty", words = L["Your kept kits will appear here by date."], readOnly = true }
        end
        local counts = Counts(kits)
        for _, kit in ipairs(kits) do
            local id = kit.id
            local key = "kit:" .. id
            rows[#rows + 1] = { key = key, words = KeptAt(kit, counts), action = function() return Pages.Open(me, id, key) end }
        end
        return Sheet(L["My kit then"], rows, "")
    end)
end

local function VictoryBoss(me, kit, entry, outing)
    local victory = ns.Memorable.Resolve({ source = "finale-victory", ownerGUID = me, ref = kit.victory })
    if not victory or victory.recordedAt ~= kit.at then return end
    local target, index = Diary.OutingAt(kit.at)
    if not target then
        -- A sparse diary can have a page for the visit but no range at the result.
        local visit = ns.history.instances[kit.victory.visitID]
        target, index = Diary.OutingAt(visit.startedAt)
    end
    if target and target.day == entry.day and target.outings[index] == outing
        and (not entry.estimateLow or kit.at >= entry.from and kit.at < entry.to) then return victory.context end
end

function Pages.Items(page, entry, manage)
    local rows = {}
    if entry.kind ~= "day" then return rows end
    local me, day = page.ctx.me, entry.day
    local outing = page.mode ~= "full" and entry.outings[page.piece]
    local association = outing and { day = day, ref = Days.ChapterDate(entry, outing).from, entryRef = outing.ref } or nil
    if manage and me == ns.ownGUID and not ns.dbReadOnly and (association or day == Kits.Day(ns.Now())) then
        local book, generation = ns.db, ns.wipeGeneration
        local label = L["Keep this kit"]
        if association then label = label .. "\n" .. L["Link what you’re wearing now to this outing."] end
        rows[1] = { key = "kit:keep", text = label, action = function()
            if ns.db == book and ns.wipeGeneration == generation and (not association or Outing(association)) then
                return Keep(me, association)
            end
            return false
        end }
    end
    local saved = Kits.List(me)
    local linked = {}
    if association then
        local aliases = {}
        for serial in pairs(outing.aliases or {}) do aliases[("e:%.0f"):format(serial)] = true end
        for _, fact in ipairs(outing.chronicle or {}) do if fact.id then aliases[fact.id] = true end end
        for _, kit in ipairs(Kits.ForOuting(me, day, association.ref, association.entryRef, aliases)) do
            linked[kit.id] = kit.association.day == day
        end
    end
    local counts = Counts(saved)
    for _, kit in ipairs(saved) do
        local id = kit.id
        local visible, boss = kit.day == day or linked[id]
        if kit.victory and association then
            boss = VictoryBoss(me, kit, entry, outing)
            visible = boss ~= nil
        end
        if visible then
            local label = Fmt(L["My kit kept on %s"], KeptAt(kit, counts))
            if boss then label = label .. "\n" .. ns.UI.JourneyText.Written(boss) end
            rows[#rows + 1] = { key = "kit:" .. id, text = label, action = function() return Pages.Open(me, id) end }
        end
    end
    return rows
end
