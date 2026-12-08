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

-- People carries the full note. Only quote it here when the whole note fits.
local function NoteLine(note)
    if not note or note:find("[\r\n]") then return end
    local _, truncated = ns.Style.TextPrefix(note, NOTE_CHARS)
    if not truncated then return note end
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

local Memory = ns.SubjectMemory
local preparation = CreateFrame("Frame", "AdventurersDiaryTooltipPreparation")
local active = setmetatable({}, { __mode = "k" })
preparation:Hide()

Memory.Register("person", function(owner, subject, checkpoint)
    local guid = subject.id
    local entry = ns.Diary.Get(guid)
    local lines, role, complete = {}, nil, true
    if ns.Setting("tooltips") then
        local profile = ns.Relationships.For(guid, owner, checkpoint)
        role = not (entry and entry.relationship) and PersonText.Relationship(profile)
        lines = RelationshipStory.Lines(guid, owner, profile)
        complete = profile.complete
    end
    local reading = { role = role }
    if #lines == 0 then
        if (entry and ns.Setting("tooltips")) or (not entry and ns.Setting("tooltipSeen")) then
            reading.sightings = ns.Sightings.Summary(guid)
            reading.seenVersion = ns.seenVersion
        end
    end
    return lines, complete, reading
end)

local function Subject(raw)
    local guid = ns.SafeGUID(raw)
    if guid then
        if guid == ns.ownGUID or ns.OwnCharacters()[guid] then return end
        local record = ns.Characters.Get(guid)
        if not (record and record.isSelf) then return { kind = "person", id = guid } end
    elseif type(raw) == "string" and raw:sub(1, 9) == "Creature-" then
        local id = ns.NpcID(raw)
        if id and id > 0 then return { kind = "creature", id = id } end
    end
end

local function Use(subject)
    return ns.Setting("tooltips") or (subject.kind == "person" and ns.Setting("tooltipSeen"))
end

local function Request(subject, priority)
    if subject and Use(subject) and Memory.Request(subject, priority) then preparation:Show() end
end

local function DisplayPerson(tooltip, guid, reading)
    local entry = ns.Diary.Get(guid)
    local relationship = reading and reading.role
    if ns.Setting("tooltips") then
        if entry then
            local tags = entry.tags[1] and ns.Diary.TagList(entry.tags)
            local role = entry.relationship or relationship
            local head = tags and role and Fmt(L["%1$s, %2$s"], tags, role) or tags or role or L["in your diary"]
            tooltip:AddLine(Fmt(L["|cffffd100Diary:|r %s"], head), 1, 1, 1, true)
            local note = NoteLine(entry.note)
            if note and note ~= "" then tooltip:AddLine(note, 0.9, 0.9, 0.9, true) end
        elseif relationship then
            tooltip:AddLine(relationship, 1, 1, 1, true)
        end
    end
    if reading and reading.sightings and reading.seenVersion == ns.seenVersion then
        local count, last = ns.Sightings.SeenBefore(guid, nil, reading.sightings)
        if count and entry then
            tooltip:AddLine(Fmt(L["Last seen %s"], Format.At(last)), 0.6, 0.6, 0.6, true)
        elseif count and count >= 2 then
            tooltip:AddLine(Fmt(L["Seen %1$s, last %2$s"], Format.Times(count), Format.At(last)), 0.6, 0.6, 0.6)
        end
    end
end

local function OnUnitTooltip(tooltip, data)
    data = ns.Plain(data)
    if type(data) ~= "table" or not tooltip.AddLine or not ns.db or not ns.ownGUID or ns.dbReadOnly then return end
    local guid = ns.Plain(data.guid)
    local subject = Subject(guid)
    if not subject or not Use(subject) then return end
    local reading = Memory.Read(subject)
    Request(subject, true)
    if tooltip.RebuildFromTooltipInfo and tooltip.GetPrimaryTooltipData and tooltip.IsObjectType
        and tooltip:IsObjectType("GameTooltip") and ns.Plain(tooltip:GetPrimaryTooltipData()) == data then
        active[tooltip] = { guid = guid, subject = subject, reading = reading, book = ns.history, owner = ns.ownGUID,
            entry = subject.kind == "person" and ns.Diary.Get(guid), diaryVersion = ns.dataVersion, seen = ns.seenVersion }
        preparation:Show()
    end
    if subject.kind == "person" then DisplayPerson(tooltip, guid, reading) end
    for _, line in ipairs(reading and reading.lines or {}) do
        tooltip:AddLine(line, 0.9, 0.9, 0.9, true)
    end
end

-- The native rebuild clears this addon's previous contribution and runs
-- normal tooltip callbacks again. Never rebuild a tooltip reused for
-- another unit or item, or one the client does not let us operate on.
local function RefreshVisible()
    for tooltip, watch in pairs(active) do
        local data = tooltip:IsShown() and ns.Plain(tooltip:GetPrimaryTooltipData())
        if type(data) ~= "table" or ns.Plain(data.type) ~= Enum.TooltipDataType.Unit
            or ns.Plain(data.guid) ~= watch.guid then
            active[tooltip] = nil
        else
            local reading = Use(watch.subject) and Memory.Read(watch.subject) or nil
            local entry = watch.subject.kind == "person" and ns.Diary.Get(watch.guid)
            local changed = reading ~= watch.reading or not Use(watch.subject) or entry ~= watch.entry
                or (entry and watch.diaryVersion ~= ns.dataVersion)
                or (reading and reading.seenVersion and watch.seen ~= ns.seenVersion)
                or watch.book ~= ns.history or watch.owner ~= ns.ownGUID
            if changed and (not watch.retryAt or ns.Now() >= watch.retryAt) then
                local allowed = not C_RestrictedActions or not C_RestrictedActions.CheckAllowProtectedFunctions
                    or C_RestrictedActions.CheckAllowProtectedFunctions(tooltip)
                if allowed then
                    local ok = pcall(tooltip.RebuildFromTooltipInfo, tooltip)
                    if active[tooltip] == watch then
                        if ok and not Use(watch.subject) then active[tooltip] = nil
                        else watch.retryAt = ns.Now() + 1 end
                    end
                else watch.retryAt = ns.Now() + 1 end
            end
            Request(watch.subject, true)
        end
    end
end

preparation:SetScript("OnUpdate", function(self)
    RefreshVisible()
    local pending = Memory.Pump()
    if not pending and not next(active) then self:Hide() end
end)

local function PrepareUnit(token, background)
    if not ns.db or ns.dbReadOnly or type(token) ~= "string" then return end
    local subject = Subject(ns.Plain(UnitGUID(token)))
    if subject and (not background or (subject.kind == "person" and ns.Diary.IsDiary(subject.id))
        or ns.History.HasRetainedSubject(ns.ownGUID, subject)) then
        Request(subject, not background)
    end
end

ns.On("PLAYER_TARGET_CHANGED", function() PrepareUnit("target") end)
ns.On("PLAYER_FOCUS_CHANGED", function() PrepareUnit("focus") end)
ns.On("UPDATE_MOUSEOVER_UNIT", function() PrepareUnit("mouseover") end)
ns.On("NAME_PLATE_UNIT_ADDED", function(_, unit) PrepareUnit(unit, true) end)
ns.On("SD_DIARY_ADDED", function(_, guid) Request(Subject(guid), true) end)
ns.On("SD_CREATURE_HISTORY_CHANGED", function(_, key)
    if type(key) == "number" then Request({ kind = "creature", id = key }, false) end
end)
ns.On("PLAYER_LOGIN", function()
    for guid in pairs(ns.history.diary) do Request(Subject(guid), false) end
end)

-- The mock also calls this when it needs the native AddLine arguments.
ns.UI.OnUnitTooltip = OnUnitTooltip

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
end
