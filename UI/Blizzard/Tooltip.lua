-- Unit tooltip lines for diary entries (REU-4), relationship notes for people
-- with recorded activity, and a sighting line for everyone else (REU-6).
--
-- Session 1 verified that TooltipDataProcessor hands over a plain GUID for
-- strangers on mouseover, target and nameplate tooltips, and keeps doing so
-- under combat lockdown. When the GUID does come back secret (an instanced
-- map, a future restriction), SafeGUID drops it and the tooltip is left
-- exactly as Blizzard built it: REU-4 says nothing is shown then.
--
-- The relationship and memory use evidence for the hovered person only.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Format, StoryText, PersonText = ns.UI.Format, ns.UI.StoryText, ns.UI.PersonText

local NOTE_CHARS = 60

-- The note's first line, limited by visible characters. Links and accents
-- stay intact when the preview needs an ellipsis.
local function NoteLine(note)
    if not note then return nil end
    local line = note:match("^[^\r\n]*")
    local prefix, truncated = ns.Style.TextPrefix(line, NOTE_CHARS)
    return truncated and (prefix .. "…") or prefix
end

-- REU-6: "Seen N times, last ...", off by default. Only what came before
-- this encounter (Sightings.SeenBefore): "last today at <now>" would say
-- nothing, and a first meeting has no line at all.
function ns.UI.SeenLine(guid, now)
    local record = ns.Characters.Get(guid)
    if not record then return nil, "no character record" end
    if record.isSelf then return nil, "one of your own characters" end

    now = now or ns.Now()
    local count, last = ns.Sightings.SeenBefore(guid, now)
    if not count then return nil, last end

    -- A single earlier sighting is too thin to be worth a line.
    if count < 2 then return nil, "seen only once before" end

    -- "Seen twice, last ...", "Seen 5 times, last ..." (Format.Times).
    return Fmt(L["Seen %1$s, last %2$s"], Format.Times(count), Format.At(last, now))
end

local function SeenLine(tooltip, guid)
    if not ns.Setting("tooltipSeen") then return end
    local line = ns.UI.SeenLine(guid)
    if line then tooltip:AddLine(line, 0.6, 0.6, 0.6) end
end

local function Recollections(guid, profile, offer)
    local owner = ns.ownGUID
    local deeds = { all = {}, recollectionOwner = owner, recollectionSessions = profile.moments, recollectionRows = profile.rows }
    for _, row in ipairs(profile.rows) do
        if row.me == owner and type(row.time) == "number" then
            local kind = ns.Rows.Get(row.type)
            if row.type == "group_join" then
                offer(L["We grouped up."], 1, row.time)
            elseif kind.directContact then
                offer(kind.directContact == "in" and L["They whispered to me."] or L["I whispered to them."], 1, row.time)
            else
                if not (kind.structural or kind.hidden or kind.chat or kind.observed) then
                    if not deeds.row then deeds.row = row
                    else deeds.all[#deeds.all + 1] = { row = row } end
                end
                if kind.activity == "trade" then
                    local place = StoryText.Place(row)
                    offer(place and Fmt(L["We traded %s.##zone"], place) or L["We traded."], place and 3 or 2, row.time)
                elseif kind.recollection then
                    offer(kind.recollection(row), 3, row.time)
                end
            end
        end
    end
    StoryText.Recollections(deeds, guid, offer)

    local quest = profile.questMemory
    if quest then
        offer(Fmt(L["I handed in “%s” while we were grouped."],
            ns.UI.JourneyText.Written(quest.title)), 3, quest.at)
    end
    for _, p in ipairs(profile.groupSessions) do
        local zone = p.zones and p.zones[#p.zones]
        if zone and zone ~= "" then
            offer(Fmt(L["I saw them %s.##zone"], ns.ZoneIn(nil, zone)), 2, p.last, 1)
        end
    end
end

local function VisitPlace(visit)
    return visit.name and visit.name ~= "" and ns.DungeonIn(visit.instanceID, visit.name)
end

local function InstanceMemory(history, raid, offer)
    local shared, visit = history.latestShared, history.latest
    if shared then
        local place = VisitPlace(shared)
        local unnamed = raid and L["We were together for a raid boss fight."]
            or L["We were together for a boss fight in a dungeon."]
        offer(place and Fmt(L["We were together for a boss fight %s.##zone"], place) or unnamed, 4, shared.endedAt)
    elseif visit then
        local place = VisitPlace(visit)
        local unnamed = raid and L["We were grouped while I was in a raid."]
            or L["We were grouped while I was in a dungeon."]
        offer(place and Fmt(L["We were grouped while I was %s.##zone"], place) or unnamed, 2, visit.endedAt, 2)
    end
end

local function MatchMemory(history, sameSide, offer)
    if not history then return end
    local match = history.latest
    local name = match.mapName
    local place = name and name ~= "" and ns.ZoneIn(nil, name)
    local plain = sameSide and L["We were on the same side in a battleground."]
        or L["We were on opposing sides in a battleground."]
    local placed = sameSide and L["We were on the same side %s.##zone"]
        or L["We were on opposing sides %s.##zone"]
    offer(place and Fmt(placed, place) or plain, place and 4 or 3, match.endedAt)
end

local function Stronger(a, b)
    if a.weight ~= b.weight then return a.weight > b.weight end
    if a.interest ~= b.interest then return a.interest > b.interest end
    if a.at ~= b.at then return a.at > b.at end
    return a.order < b.order
end

local function RememberedMoment(guid, profile)
    local candidates = {}
    local function Offer(text, weight, at, interest)
        if not text or type(at) ~= "number" then return end
        local order = #candidates + 1
        candidates[order] = { text = text, weight = weight, at = at, interest = interest or 0, order = order }
    end
    InstanceMemory(profile.dungeons, false, Offer)
    InstanceMemory(profile.raids, true, Offer)
    local matches = profile.matches
    if matches then
        MatchMemory(matches.with, true, Offer)
        MatchMemory(matches.against, false, Offer)
    end
    Recollections(guid, profile, Offer)

    table.sort(candidates, Stronger)
    for _, candidate in ipairs(candidates) do
        local text = candidate.text
        if type(text) == "function" then text = text() end
        if text and text ~= "" then return text end
    end
end

local function OnUnitTooltip(tooltip, data)
    if not data or not tooltip.AddLine or not ns.db then return end

    local guid = ns.SafeGUID(data.guid)
    if not guid or not ns.ownGUID or guid == ns.ownGUID then return end
    local record = ns.Characters.Get(guid)
    if (record and record.isSelf) or ns.OwnCharacters()[guid] then return end

    local entry = ns.Diary.Get(guid)
    if not ns.Setting("tooltips") then
        if not entry then SeenLine(tooltip, guid) end
        return
    end
    local profile = ns.Relationships.For(guid, ns.ownGUID)
    local relationship = not (entry and entry.relationship) and PersonText.Relationship(profile)
    local moment = RememberedMoment(guid, profile)
    if not entry then
        if relationship then tooltip:AddLine(relationship, 1, 1, 1, true) end
        if moment then tooltip:AddLine(moment, 0.9, 0.9, 0.9, true) else SeenLine(tooltip, guid) end
        return
    end

    local tags = entry.tags[1] and ns.Diary.TagList(entry.tags)
    local role = entry.relationship or relationship
    local head = tags and role and Fmt(L["%1$s, %2$s"], tags, role) or tags or role or L["in your diary"]
    tooltip:AddLine(Fmt(L["|cffffd100Diary:|r %s"], head), 1, 1, 1, true)

    local note = NoteLine(entry.note)
    if note and note ~= "" then
        tooltip:AddLine(note, 0.9, 0.9, 0.9, true)
    end
    if moment then
        tooltip:AddLine(moment, 0.9, 0.9, 0.9, true)
    else
        local count, last = ns.Sightings.SeenBefore(guid)
        if count then tooltip:AddLine(Fmt(L["Last seen %s"], Format.At(last)), 0.6, 0.6, 0.6, true) end
    end
end

-- The mock also calls this when it needs the native AddLine arguments.
ns.UI.OnUnitTooltip = OnUnitTooltip

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
end
