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

local function Standing(rec, owner)
    if not rec or not rec.title then return end
    local title = Text.Written(rec.title)
    local previous, current = tonumber(rec.before), tonumber(rec.after)
    local before, after = Label(previous, owner), Label(current, owner)
    if before and after and previous ~= current then
        local words = current > previous and L["My standing with %3$s rose from %1$s to %2$s."]
            or L["My standing with %3$s fell from %1$s to %2$s."]
        return Fmt(words, before, after, title)
    end
    if after then return Fmt(L["I was now %1$s with %2$s."], after, title) end
    return Fmt(L["My standing with %s changed."], title)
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

Text.RegisterLines("reputation", { at = 59, lines = function(entry)
    local changes = entry.reputationChanges
    return Standing(changes and changes[#changes], entry.me)
end, episodes = Text.RecordEpisodes("reputationChanges", 35, function(rec, entry)
    return { text = Standing(rec, entry.me), title = rec.title and Text.Written(rec.title), thread = rec.factionID and ("faction:" .. rec.factionID) }
end) })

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
