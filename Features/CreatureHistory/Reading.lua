local _, ns = ...
local History, L, Fmt = ns.CreatureHistory, ns.L, ns.Fmt
local Format = ns.UI.Format

function History.LootName(link)
    return link:match("|h%[(.-)%]|h")
end

local function AddItem(items, item, count)
    if count <= 0 then return end
    local saved = items[item.link]
    if saved then
        saved.count = saved.count + count
        saved.icon = saved.icon or item.icon
    else
        items[item.link] = { link = item.link, icon = item.icon, count = count }
    end
end

local function Collect(entry, mine, party, unknown)
    local byLink, received = {}, {}
    for _, item in ipairs(entry.loot or {}) do byLink[item.link] = item end
    for _, receipt in ipairs(entry.lootReceipts or {}) do
        local item = ns.SafeGUID(receipt.recipient) and byLink[receipt.link]
        if item then
            local items = receipt.recipient == entry.me and mine or party
            AddItem(items, item, receipt.count)
            received[receipt.link] = (received[receipt.link] or 0) + receipt.count
        end
    end
    for _, item in ipairs(entry.loot or {}) do
        AddItem(unknown, item, (item.count or 1) - (received[item.link] or 0))
    end
end

local function Groups(mine, party, unknown, ownLabel, ordered)
    local groups = {}
    local function Add(key, label, byLink)
        local items = {}
        if ordered then
            for _, item in ipairs(ordered) do items[#items + 1] = byLink[item.link] end
        else
            for _, item in pairs(byLink) do items[#items + 1] = item end
            table.sort(items, function(a, b)
                local nameA, nameB = History.LootName(a.link) or a.link, History.LootName(b.link) or b.link
                if nameA ~= nameB then return nameA < nameB end
                return a.link < b.link
            end)
        end
        if #items == 0 then return end
        groups[#groups + 1] = { key = key, label = label, items = items }
    end
    Add("mine", ownLabel, mine)
    Add("party", L["Party looted"], party)
    Add("unknown", L["Recipient unknown"], unknown)
    return groups
end

function History.EncounterLoot(entry)
    local mine, party, unknown = {}, {}, {}
    Collect(entry, mine, party, unknown)
    local label = L["You looted"]
    if next(mine) and entry.me ~= ns.ownGUID then
        local name = ns.Characters.FullName(entry.me)
        label = name and Fmt(L["%s looted"], name) or L["Your other character looted"]
    end
    return Groups(mine, party, unknown, label, entry.loot)
end

function History.LootDetails(profile)
    local mine, party, unknown = {}, {}, {}
    local allCharacters
    for _, entry in ipairs(profile.encounters) do
        Collect(entry, mine, party, unknown)
        if not allCharacters and entry.me ~= ns.ownGUID then
            for _, receipt in ipairs(entry.lootReceipts or {}) do
                if receipt.recipient == entry.me then allCharacters = true; break end
            end
        end
    end
    return Groups(mine, party, unknown, allCharacters and L["Your characters looted"] or L["You looted"])
end

-- Older creature deaths lack an owner. The same recap could also leave a
-- death in the character's diary at the exact same time for the same NPC.
function History.DeathVictims(profile)
    local victims, unresolved = {}, {}
    local first, last
    for _, row in ipairs(profile.encounters) do
        if row.kind == "death" then
            local owner = History.Owner(row)
            if owner then
                victims[row] = owner
            elseif profile.npcID then
                unresolved[#unresolved + 1] = row
                first, last = first or row.time, row.time
            end
        end
    end
    if not first then return victims end

    local byTime = {}
    for _, row in ipairs(unresolved) do byTime[row.time] = {} end
    for owner in pairs(ns.history.journey) do
        for _, death in ipairs(ns.Deaths.History(owner, first, last + 1)) do
            local match = byTime[death.t]
            if match and death.npcID == profile.npcID then
                if match.owner and match.owner ~= owner then match.ambiguous = true end
                match.owner = owner
            end
        end
    end
    for _, row in ipairs(unresolved) do
        local match = byTime[row.time]
        if not match.ambiguous then victims[row] = match.owner end
    end
    return victims
end

function History.DeathOutcome(victim)
    if victim and victim == ns.ownGUID then return L["Killed you"] end
    local own = victim and ns.OwnCharacters()[victim]
    local name = victim and (ns.Characters.FullName(victim) or (own and ns.JoinName(own.first, own.surname)))
    return name and Fmt(L["Killed %s##creature victim"], name) or L["Killed someone (name unknown)"]
end

local function Place(row)
    if row.subZone and row.subZone ~= "" and row.subZone ~= row.zone then return nil, row.subZone, "at" end
    local zone = row.zone or (row.mapID and ns.MapName(row.mapID))
    if zone and zone ~= "" then return row.mapID, zone, "in" end
end

local function SamePlace(a, b)
    local mapA, nameA = Place(a)
    local mapB, nameB = Place(b)
    return nameA and nameA == nameB and (not mapA or not mapB or mapA == mapB)
        and (not a.mapID or not b.mapID or a.mapID == b.mapID)
        and (not a.zone or not b.zone or a.zone == b.zone)
end

local function DeathNote(death, victory)
    local map, zone = Place(death)
    local line = zone and Fmt(L["It slew me %s.##zone"], ns.ZoneIn(map, zone)) or L["It slew me."]
    if not victory then return line end
    local days = Format.DaysBack(death.time, victory.time)
    if days == 0 then return line .. " " .. L["Later that day I fought there again and won."] end
    if days == 1 then return line .. " " .. L["The next day I fought there again and won."] end
    return line .. " " .. L["I fought there again and won."]
end

local function FightNote(row)
    local map, zone, role = Place(row)
    local place = zone and ns.ZoneIn(map, zone, role)
    if row.kind == "kill" then
        return place and Fmt(L["I brought it down %s.##zone"], place) or L["I brought it down."]
    end
    return place and Fmt(L["I fought it %s.##zone"], place) or L["I fought it."]
end

local function LootNote(row)
    local mine, party
    for _, receipt in ipairs(row.lootReceipts or {}) do
        if receipt.quest or (ns.Timeline.Quality(receipt.link) or 0) >= 3 then
            local item = ns.SafeGUID(receipt.recipient) and History.LootName(receipt.link)
            if item and receipt.recipient == row.me then
                mine = mine or Fmt(receipt.quest and L["I took %s from it for a quest."] or L["I took %s from it."], item)
            elseif item and not party then
                local name = ns.Characters.FullName(receipt.recipient)
                party = name and Fmt(L["%1$s came away with %2$s."], name, item)
                    or Fmt(L["A party member came away with %s."], item)
            end
        end
        if mine and party then return mine .. " " .. party end
    end
    return mine or party
end

function History.FieldNote(profile, owner, victims)
    if not owner then return end
    local encounters = profile.encounters
    victims = victims or History.DeathVictims(profile)
    local death, kill, fight, find
    for i = #encounters, 1, -1 do
        local row = encounters[i]
        if victims[row] == owner and not death then death = row end
        if row.me == owner then
            if not find and row.lootReceipts then find = LootNote(row) end
            if row.kind == "kill" and row.personal and not kill then kill = row end
            -- A dungeon pull describes the group's result. Outdoors, an attempt comes from an observed fight.
            if row.kind == "attempt" and not row.visitID and not fight then fight = row end
        end
    end

    if death then
        for i = #encounters, 1, -1 do
            local row = encounters[i]
            if row.time <= death.time then break end
            if row.me == owner and row.kind == "kill" and row.personal and SamePlace(death, row) then
                return DeathNote(death, row)
            end
        end
    end
    if find then return find end
    if death then return DeathNote(death) end
    if kill or fight then return FightNote(kill or fight) end
end
