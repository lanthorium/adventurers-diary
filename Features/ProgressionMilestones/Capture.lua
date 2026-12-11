-- Forever exposes PvP Rank Points through major faction 2800. The renown
-- event gives the old and new levels, and the progression read confirms
-- the new one. Login state is only a comparison point for future events.
-- Forever's Legacy panel reads the point reward for each challenge and
-- completion credit for this character. An account completion alone
-- supplies neither the actor nor the date of the character's accomplishment.
local _, ns = ...
local Journey, Progression = ns.Journey, ns.ProgressionMilestones
local PVP_FACTION = 2800
local KNOWN_LEGACY_CATEGORIES = {
    -- Class categories (Blizzard's Constants.LegacyConsts default categories).
    [15577] = true, [15578] = true, [15579] = true, [15580] = true, [15581] = true,
    [15582] = true, [15583] = true, [15584] = true, [15585] = true,
    -- Tradeskills and adventure, exploration, endgame, PvP and Encore categories.
    [15587] = true, [15588] = true, [15589] = true, [15590] = true, [15591] = true,
    [15592] = true, [15593] = true, [15594] = true, [15596] = true, [15597] = true,
    [15598] = true, [15620] = true,
}
local worldReady, baseline, pendingRank
local pendingChallenges = {}

local function Read(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok then return ns.Plain(value) end
end

local function Integer(value)
    value = ns.Plain(value)
    if type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0 then return value end
end

local function Live()
    return worldReady and not ns.dbReadOnly and Journey.Kept() or nil
end

local function ReadRank()
    local data = Read(C_MajorFactions and C_MajorFactions.GetMajorFactionProgressionInfo, PVP_FACTION)
    if type(data) ~= "table" then return end
    local rank, max = Integer(data.renownLevel), Integer(data.maxLevel)
    if rank and max and max > 0 and rank <= max then return rank end
end

local function Rebaseline()
    pendingRank = nil
    pendingChallenges = {}
    local journey = Live()
    baseline = journey and { journey = journey, rank = ReadRank() } or nil
end

local function ResetWorld()
    worldReady = false
    Rebaseline()
end

local function ConfirmRank(ticket, retries)
    if pendingRank ~= ticket or Live() ~= ticket.snapshot.journey then return end
    local rank = ReadRank()
    if rank == ticket.after then
        local snapshot = ticket.snapshot
        pendingRank, snapshot.rank = nil, rank
        if rank > ticket.before then
            Journey.Append(snapshot.journey, Progression.list,
                { t = ticket.at, kind = "rank", factionID = PVP_FACTION, before = ticket.before, rank = rank }, ticket.where)
        end
    elseif retries > 0 then
        ns.After(.25, function() ConfirmRank(ticket, retries - 1) end)
    else
        -- A different readable rank is useful only as the next comparison.
        pendingRank, ticket.snapshot.rank = nil, rank
    end
end

local function RankChanged(_, faction, after, before)
    if Integer(faction) ~= PVP_FACTION or not baseline or Live() ~= baseline.journey then return end
    after, before = Integer(after), Integer(before)
    if not (after and before) or after == before then return end
    if pendingRank and pendingRank.after == after and pendingRank.before == before then return end
    -- Consecutive changes can arrive before the progression read settles.
    if pendingRank and pendingRank.after == before then before = pendingRank.before end
    if baseline.rank ~= before then
        -- A login or a gap cannot show what happened. It can supply a new
        -- baseline once a readable copy of the reported state arrives.
        if not pendingRank and ReadRank() == after then baseline.rank = after end
        return
    end
    local ticket = { snapshot = baseline, after = after, before = before, at = ns.Now(), where = ns.Where() }
    pendingRank = ticket
    ConfirmRank(ticket, 2)
end

local function ChallengeName(id)
    if type(GetAchievementInfo) ~= "function" then return end
    local ok, actualID, name, _, completed, _, _, _, _, _, _, _, guild, earnedByMe = pcall(GetAchievementInfo, id)
    if not ok or Integer(actualID) ~= id or ns.Plain(completed) ~= true
        or ns.Plain(guild) ~= false or ns.Plain(earnedByMe) ~= true then return end
    return ns.Diary.Clean(ns.Plain(name), 160)
end

local function LegacyCategory(id)
    local category = Integer(Read(GetAchievementCategory, id))
    if not category or category == 0 then return end
    if KNOWN_LEGACY_CATEGORIES[category] then return category end

    -- Blizzard_LegacyAchievementOverrides.lua uses this currency to read
    -- challenge points. The reward also identifies newly added categories.
    local constants = Constants and Constants.LegacyConsts
    local currency = constants and Integer(constants.LEGACY_POINTS_TRAIT_CURRENCY_ID)
    if not currency or currency == 0 then return end
    local points = Integer(Read(C_Traits and C_Traits.GetTraitCurrencyForAchievement, currency, id))
    if points and points > 0 then return category end
end

local function ConfirmChallenge(id, ticket, retries)
    if pendingChallenges[id] ~= ticket or Live() ~= ticket.journey then return end
    local category = LegacyCategory(id)
    local name = category and ChallengeName(id)
    if name then
        pendingChallenges[id] = nil
        if not Progression.HasChallenge(ticket.journey, id) then
            Journey.Append(ticket.journey, Progression.list,
                { t = ticket.at, kind = "legacy", achievementID = id, categoryID = category, name = name }, ticket.where)
        end
    elseif retries > 0 then
        ns.After(.25, function() ConfirmChallenge(id, ticket, retries - 1) end)
    else
        pendingChallenges[id] = nil
    end
end

local function AchievementEarned(_, achievementID, alreadyEarned)
    local journey, id = Live(), Integer(achievementID)
    if not journey or not id or id == 0 or type(ToggleLegacySystemUI) ~= "function"
        or ns.IsSecret(alreadyEarned) or (alreadyEarned ~= nil and alreadyEarned ~= false)
        or pendingChallenges[id] or Progression.HasChallenge(journey, id) then return end
    local ticket = { journey = journey, at = ns.Now(), where = ns.Where() }
    pendingChallenges[id] = ticket
    ConfirmChallenge(id, ticket, 2)
end

ns.On("PLAYER_ENTERING_WORLD", ResetWorld)
ns.On("PLAYER_LEAVING_WORLD", ResetWorld)
ns.On("PLAYER_LOGOUT", ResetWorld)
ns.On("SD_WORLD_SETTLED", function()
    worldReady = true
    Rebaseline()
end)
ns.On("SD_SETTING_CHANGED", function(_, key)
    if key == "keepRoute" then Rebaseline() end
end)
ns.On("MAJOR_FACTION_RENOWN_LEVEL_CHANGED", RankChanged)
ns.On("ACHIEVEMENT_EARNED", AchievementEarned)
