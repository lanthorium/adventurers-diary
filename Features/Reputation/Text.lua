-- Standard standing labels are the same ones the player's Reputation
-- tab uses. The story describes the recorded change between two tiers.
local _, ns = ...
local Text, L, Fmt = ns.UI.JourneyText, ns.L, ns.Fmt

local function Label(reaction, owner)
    if not reaction then return end
    local key = "FACTION_STANDING_LABEL" .. reaction
    local character = owner and ns.Characters.Get(owner)
    local gender = character and character.sex
    if not gender and (not owner or owner == ns.ownGUID) and UnitSex then
        gender = ns.Plain(UnitSex("player"))
    end
    local label = GetText and gender and ns.Plain(GetText(key, gender)) or ns.Plain(_G[key])
    if type(label) == "string" and label ~= "" and label ~= key then return Text.Written(label) end
end

local STANDING_FIELDS = { "t", "title", "factionID", "before", "after", "observedSince" }

local function Tier(value)
    local reaction = tonumber(value)
    -- The capture records standard reputation, whose reaction tiers run from 1 to 8.
    if reaction and reaction >= 1 and reaction <= 8 and reaction % 1 == 0 then return reaction end
end

ns.Milestones.RegisterList("reputationChanges", L["Reputation"], function(record, _, owner)
    local before, after = Tier(record.before), Tier(record.after)
    local name = ns.Diary.Clean(record.title, 160)
    if name and before and after and after > before and after >= 5 then
        local standing = Label(after, owner)
        if standing then return Fmt(L["Reached %1$s with %2$s"], standing, name) end
    end
end)

local function Standing(rec, owner)
    if not rec or not rec.title then return end
    local title = Text.Written(rec.title)
    local previous, current = Tier(rec.before), Tier(rec.after)
    local before, after = Label(previous, owner), Label(current, owner)
    if previous and current and previous ~= current then
        local rose = current > previous
        if before and after then
            local words = rose and L["My standing with %3$s rose from %1$s to %2$s."]
                or L["My standing with %3$s fell from %1$s to %2$s."]
            return Fmt(words, before, after, title), before, after
        elseif after then
            return Fmt(rose and L["My standing with %1$s rose to %2$s."]
                or L["My standing with %1$s fell to %2$s."], title, after)
        elseif before then
            return Fmt(rose and L["My standing with %1$s rose above %2$s."]
                or L["My standing with %1$s fell below %2$s."], title, before)
        end
        return Fmt(rose and L["My standing with %s improved."] or L["My standing with %s fell."], title)
    end
    if after then return Fmt(L["I was now %1$s with %2$s."], after, title) end
    return Fmt(L["My standing with %s changed."], title)
end

local function ContinuesStanding(previous, next)
    local first, later = previous.standing, next.standing
    return first and later and not (previous.manuallyChosen or next.manuallyChosen)
        and next.previousStanding == first and first.title == later.title
        and first.after == later.before and previous.at < next.at and later.observedSince >= previous.at
        and (first.after > first.before) == (later.after > later.before)
end

local function StandingPassage(group)
    local last = group[#group]
    local sources, sentences = {}, { group[1].text }
    for i, episode in ipairs(group) do
        sources[i] = { record = episode.standing, fields = STANDING_FIELDS }
        if i > 1 then sentences[i] = Fmt(L["Later I was %s.##faction standing"], episode.afterStanding) end
    end
    local words = table.concat(sentences, " ")
    return words, { Text.Narrative.Claim("reputation.standing-continued", "successive-recorded-standing-changes",
        last.at, words, sources, { faction = last.standing.factionID }) }
end

local function PointWords(rec)
    if type(rec.title) ~= "string" or type(rec.delta) ~= "number" or rec.delta == 0 then return end
    local template = rec.delta > 0 and L["I gained %1$d reputation with %2$s."] or L["I lost %1$d reputation with %2$s."]
    return Fmt(template, math.abs(rec.delta), Text.Written(rec.title))
end

local POINT_FIELDS = { "t", "title", "delta", "factionID" }
local function PointClaim(rec, words, source)
    source.fields = POINT_FIELDS
    return Text.Narrative.Claim("reputation.points", "recorded-reputation-points", rec.t, words, { source },
        { faction = rec.factionID, delta = rec.delta })
end

ns.Reputation.pointHistory.historyWords = function(rec, row)
    local words = PointWords(rec)
    if words then return words, nil, { PointClaim(rec, words, { ref = row.ref }) } end
end

local function StandingEpisodes(entry, journey, add)
    local previous, latest = {}, {}
    if entry.kind == "day" then
        for _, record in ipairs(entry.reputationChanges or {}) do
            local faction = record.factionID
            if type(faction) == "number" then previous[record], latest[faction] = latest[faction], record end
        end
    end
    local write = Text.RecordEpisodes("reputationChanges", 35, function(rec)
        local words, before, after = Standing(rec, entry.me)
        if not words then return end
        local beat = { text = words, title = Text.Written(rec.title),
            thread = rec.factionID and ("faction:" .. rec.factionID) }
        if entry.kind == "day" and before and after and type(rec.factionID) == "number"
            and type(rec.observedSince) == "number" and rec.observedSince < rec.t
            and type(rec.before) == "number" and type(rec.after) == "number" then
            beat.standing, beat.afterStanding, beat.previousStanding = rec, after, previous[rec]
            beat.join, beat.compose, beat.supporting = ContinuesStanding, StandingPassage, true
        end
        return beat
    end)
    write(entry, journey, add)
end

Text.RegisterLines("reputation", { at = 59, episodes = StandingEpisodes, lines = function(entry)
    local changes = entry.reputationChanges or {}
    if entry.kind ~= "day" then
        local words = Standing(changes[#changes], entry.me)
        return words
    end
    local lines = {}
    for i, record in ipairs(changes) do
        local words = Standing(record, entry.me)
        if words then
            local claim = Text.Narrative.Claim("reputation.standing-changed", "recorded-standing-change",
                record.t, words, { { record = record, fields = STANDING_FIELDS } }, { faction = record.factionID })
            lines[#lines + 1] = { text = words, key = record.diaryRecordID or ("legacy:" .. i), claims = { claim } }
        end
    end
    if #lines > 0 then return lines end
end })

Text.RegisterLines("reputation-points", { at = 59.1, onlyInDetails = true, lines = function(entry)
    local lines = {}
    for _, rec in ipairs(entry[ns.Reputation.points] or {}) do
        local words = PointWords(rec)
        if words then
            lines[#lines + 1] = { text = words, key = rec.diaryRecordID or #lines + 1,
                claims = { PointClaim(rec, words, { record = rec }) } }
        end
    end
    if #lines > 0 then return lines end
end })
