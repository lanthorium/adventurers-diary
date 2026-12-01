-- Unit tooltip lines for diary entries (REU-4), relationship notes for people
-- with recorded activity, and a sighting line for everyone else (REU-6).
--
-- Session 1 verified that TooltipDataProcessor hands over a plain GUID for
-- strangers on mouseover, target and nameplate tooltips, and keeps doing so
-- under combat lockdown. When the GUID does come back secret (an instanced
-- map, a future restriction), SafeGUID drops it and the tooltip is left
-- exactly as Blizzard built it: REU-4 says nothing is shown then.
--
-- Stats come from ns.People.Stats, which works out one person at a time, so
-- a mouseover never pays for rebuilding the whole journal index.

local addonName, ns = ...

local L, Fmt = ns.L, ns.Fmt

local Format, StoryText = ns.UI.Format, ns.UI.StoryText

local NOTE_CHARS = 60
local MAX_RELATIONSHIP_LINES = 3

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
    local whispers = {}
    for _, row in ipairs(profile.rows) do
        if row.me == owner and type(row.time) == "number" then
            local kind = ns.Rows.Get(row.type)
            if row.type == "group_join" then
                offer(L["We grouped up."], 2, row.time, "group")
            elseif kind.directContact then
                local direction = kind.directContact
                whispers[direction] = math.max(whispers[direction] or 0, row.time)
            else
                if not (kind.structural or kind.hidden or kind.chat or kind.observed) then
                    if not deeds.row then deeds.row = row
                    else deeds.all[#deeds.all + 1] = { row = row } end
                end
                if kind.activity == "trade" then
                    local place = StoryText.Place(row)
                    offer(place and Fmt(L["We traded %s.##zone"], place) or L["We traded."], 3, row.time, "trade")
                elseif kind.recollection then
                    local text, family = kind.recollection(row)
                    offer(text, 3, row.time, family or (kind.relationship and kind.relationship(row)) or row.type)
                end
            end
        end
    end
    local incoming, outgoing = whispers["in"], whispers.out
    if incoming or outgoing then
        local text = incoming and outgoing and L["We exchanged whispers."]
            or incoming and L["They whispered to me."] or L["I whispered to them."]
        offer(text, incoming and outgoing and 3 or 1, math.max(incoming or 0, outgoing or 0), "whisper")
    end
    StoryText.Recollections(deeds, guid, offer)

    local quest = profile.questMemory
    if quest then
        offer(Fmt(L["I handed in “%s” while we were grouped."],
            ns.UI.JourneyText.Written(quest.title)), 3, quest.at, "quest")
    end
    for _, p in ipairs(profile.groupSessions) do
        local zone = p.zones and p.zones[#p.zones]
        if zone and zone ~= "" then
            offer(Fmt(L["We spent time together %s.##zone"], ns.ZoneIn(nil, zone)), 2, p.last, "group", 1)
        elseif not p.zones and (p.seconds or 0) > 0 then
            local text = p.seconds >= 60 and Fmt(L["We spent %s together."], Format.Duration(p.seconds))
                or L["We spent time together."]
            offer(text, 2, p.last, "group", 1)
        end
    end
end

local function VisitPlace(visit)
    return visit.name and visit.name ~= "" and ns.DungeonIn(visit.instanceID, visit.name)
end

local function InstanceMemory(history, words, offer)
    local shared, visit = history.latestShared, history.latest
    if shared then
        local place = VisitPlace(shared)
        offer(place and Fmt(L["We were together for a boss fight %s.##zone"], place) or words.unnamedShared,
            4, shared.endedAt, words.family)
    elseif visit then
        local place = VisitPlace(visit)
        offer(place and Fmt(L["We were grouped while I was %s.##zone"], place) or words.unnamedRoster,
            4, visit.endedAt, words.family)
    end
end

local INSTANCE_WORDS = {
    { family = "dungeon", role = L["dungeon companion##relationship"],
        shared = L["We were together for a boss fight in %d dungeon run.|We were together for boss fights in %d dungeon runs.##plural"],
        roster = L["We were grouped during %d of my dungeon visits."],
        other = L["We were also grouped during another dungeon visit of mine.|We were also grouped during %d other dungeon visits of mine.##plural"],
        unnamedShared = L["We were together for a boss fight in a dungeon."],
        unnamedRoster = L["We were grouped while I was in a dungeon."] },
    { family = "raid", role = L["raid companion##relationship"],
        shared = L["We were together for a boss fight in %d raid.|We were together for boss fights in %d raids.##plural"],
        roster = L["We were grouped during %d of my raids."],
        other = L["We were also grouped during another raid I joined.|We were also grouped during %d other raids I joined.##plural"],
        unnamedShared = L["We were together for a raid boss fight."],
        unnamedRoster = L["We were grouped while I was in a raid."] },
}

local MATCH_WORDS = {
    with = { family = "battleground-with", place = L["We were on the same side %s.##zone"],
        plain = L["We were on the same side in a battleground."],
        count = L["We were on the same side in %d battleground match.|We were on the same side in %d battleground matches.##plural"] },
    against = { family = "battleground-against", place = L["We were on opposing sides %s.##zone"],
        plain = L["We were on opposing sides in a battleground."],
        count = L["We were on opposing sides in %d battleground match.|We were on opposing sides in %d battleground matches.##plural"] },
}

local function MatchMemory(history, words, offer)
    if not history then return end
    local match = history.latest
    local name = match.mapName
    local place = name and name ~= "" and ns.ZoneIn(nil, name)
    local text = history.count >= 2 and ns.Plural(history.count, words.count)
        or place and Fmt(words.place, place) or words.plain
    offer(text, 4, match.endedAt, words.family)
end

local ACTIVITY_WORDS = {
    { family = "travel", role = L["travel companion##relationship"],
        count = L["We shared part of %d journey.|We shared part of %d journeys.##plural"] },
    { family = "duel", role = L["duelling partner##relationship"],
        count = L["We duelled on %d occasion.|We duelled on %d separate occasions.##plural"] },
    { family = "trade", role = L["trading partner##relationship"], spread = true,
        count = L["We traded %d time.|We traded %d times.##plural"] },
}

local function Stronger(a, b)
    if a.weight ~= b.weight then return a.weight > b.weight end
    if a.at ~= b.at then return a.at > b.at end
    if a.interest ~= b.interest then return a.interest > b.interest end
    return a.order < b.order
end

local function RelationshipLines(guid)
    local profile = ns.Relationships.For(guid, ns.ownGUID)
    local candidates, roles, roleCount = {}, {}, 0
    local function Offer(text, weight, at, family, interest)
        if not text or type(at) ~= "number" then return end
        local order = #candidates + 1
        candidates[order] = { text = text, weight = weight, at = at, family = family, interest = interest or 0, order = order }
    end
    local function Established(family, title, detail)
        roleCount = roleCount + 1
        if roleCount <= MAX_RELATIONSHIP_LINES then roles[#roles + 1] = title end
        Offer(detail, 6, -roleCount, family)
    end
    if profile.questing then
        Established("quest", L["questing buddy##relationship"], ns.Plural(profile.questCount,
            L["I handed in %d quest while we were grouped.|I handed in %d different quests while we were grouped.##plural"]))
    end
    for _, words in ipairs(INSTANCE_WORDS) do
        local family = words.family
        local history = family == "raid" and profile.raids or profile.dungeons
        if history.shared >= 2 then
            Established(family, words.role, ns.Plural(history.shared, words.shared))
        end
        if history.count >= 2 and history.count > history.shared then
            local at = history.latest and history.latest.endedAt or 0
            if history.shared == 0 then
                Offer(Fmt(words.roster, history.count), 5, at, family)
            else
                Offer(ns.Plural(history.count - history.shared, words.other), 3, at, family .. "-roster")
            end
        end
        InstanceMemory(history, words, Offer)
    end
    local matches = profile.matches
    if matches and matches.with and matches.with.count >= 2 then
        Established("battleground-with", L["battleground teammate##relationship"],
            ns.Plural(matches.with.count, MATCH_WORDS.with.count))
    end
    for _, words in ipairs(ACTIVITY_WORDS) do
        local history = profile.activities[words.family]
        if history and history.count >= 2 then
            local detail = ns.Plural(history.count, words.count)
            if not words.spread or ns.CountKeys(history.days) >= 2 then
                Established(words.family, words.role, detail)
            else
                Offer(detail, 4, history.last, words.family)
            end
        end
    end
    if #roles == 0 and profile.partyDays >= 3 then
        Established("group", L["regular party companion##relationship"], ns.Plural(profile.partyDays,
            L["We grouped up on %d day.|We grouped up on %d different days.##plural"]))
    end

    if matches then
        MatchMemory(matches.with, MATCH_WORDS.with, Offer)
        MatchMemory(matches.against, MATCH_WORDS.against, Offer)
    end
    Recollections(guid, profile, Offer)

    -- A role's evidence comes first. The remaining lines remember distinct
    -- events rather than repeating the same kind or padding with weak cues.
    table.sort(candidates, Stronger)
    local lines, covered = {}, {}
    for _, candidate in ipairs(candidates) do
        if #lines == MAX_RELATIONSHIP_LINES or (#lines > 0 and candidate.weight < 3) then break end
        if not covered[candidate.family] then
            local text = candidate.text
            if type(text) == "function" then text = text() end
            if text then
                lines[#lines + 1], covered[candidate.family] = text, true
            end
        end
    end
    local title = Format.List(roles)
    return title and ns.Locale.grammar.Capital(title), lines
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
    local relationship, lines = RelationshipLines(guid)
    if not entry then
        if relationship then tooltip:AddLine(relationship, 1, 1, 1, true) end
        for _, line in ipairs(lines) do tooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
        if #lines == 0 then SeenLine(tooltip, guid) end
        return
    end

    local s = ns.People.Stats(guid)
    if not s then return end

    local tags = entry.tags[1] and ns.Diary.TagList(entry.tags)
    local role = entry.relationship or relationship
    local head = tags and role and Fmt(L["%1$s, %2$s"], tags, role) or tags or role or L["in your diary"]
    tooltip:AddLine(Fmt(L["|cffffd100Diary:|r %s"], head), 1, 1, 1, true)

    local note = NoteLine(entry.note)
    if note and note ~= "" then
        tooltip:AddLine(note, 0.9, 0.9, 0.9, true)
    end
    for _, line in ipairs(lines) do tooltip:AddLine(line, 0.9, 0.9, 0.9, true) end

    if s.timesMet > 0 then
        tooltip:AddLine(ns.Plural(s.timesMet, L["Met %1$d time, last %2$s|Met %1$d times, last %2$s##plural"],
            s.timesMet, Format.Ago(s.lastMet)), 0.6, 0.6, 0.6)
    else
        -- Before this encounter, as SeenLine: hovering them has just moved
        -- `seen` to now.
        local count, last = ns.Sightings.SeenBefore(guid)
        if count then
            tooltip:AddLine(Fmt(L["Last seen %s"], Format.At(last)), 0.6, 0.6, 0.6)
        end
    end
end

-- The mock also calls this when it needs the native AddLine arguments.
ns.UI.OnUnitTooltip = OnUnitTooltip

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
end
