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

local Format, PersonText, RelationshipStory = ns.UI.Format, ns.UI.PersonText, ns.UI.RelationshipStory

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
    local lines = RelationshipStory.Lines(guid, ns.ownGUID, profile)
    if not entry then
        if relationship then tooltip:AddLine(relationship, 1, 1, 1, true) end
        if #lines == 0 then SeenLine(tooltip, guid) end
        for _, line in ipairs(lines) do tooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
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
    if #lines > 0 then
        for _, line in ipairs(lines) do tooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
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
